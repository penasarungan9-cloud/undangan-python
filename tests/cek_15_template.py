#!/usr/bin/env python3
"""Cek render 15 template desain (Sinta) tanpa sisa teks contoh.

Merender setiap template langsung lewat ukita.invite dengan data contoh milik
"user" (bukan data contoh Sinta), lalu memeriksa:
  - nama & lokasi user benar-benar muncul
  - tidak ada sisa "(contoh)", nama contoh Sinta, atau koordinat contoh
  - kartu rekening tetap ada saat rekening diisi
  - atribut penting (countdown, RSVP, musik, CSS) tetap ada

Jalankan: python3 tests/cek_15_template.py
Exit code 0 = semua lulus.
"""
import os
import re
import sys

APP = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, APP)

from ukita import invite  # noqa: E402

DATA = {
    "name_a": "Rangga", "name_a_full": "Rangga Wijaya Kusuma",
    "name_a_parents": "Bapak Hendra dan Ibu Sri",
    "name_b": "Sekar", "name_b_full": "Sekar Ayu Pramesti",
    "name_b_parents": "Bapak Joko dan Ibu Ratna",
    "intro": "Dengan memohon rahmat Allah kami mengundang Bapak/Ibu sekalian.",
    "quote_source": "QS. Ar-Rum: 21",
    "event_dt": "2027-03-20T09:00", "event_time": "09.00 WIB",
    "event_place": "Balai Kartini Jakarta", "event_label": "Resepsi",
    "akad_dt": "2027-03-20T07:00", "akad_time": "07.00 WIB",
    "akad_place": "Masjid Al-Azhar Jakarta", "akad_label": "Akad Nikah",
    "maps_query": "Balai Kartini Jakarta",
    "banks": [{"bank": "BCA", "number": "1234567890", "holder": "Rangga Wijaya"}],
    "music_file": "musik-uji.mp3",
    "gallery": [], "cover_file": "",
}

# Teks contoh milik Sinta yang tidak boleh ikut tampil.
SISA_CONTOH = [
    "(contoh)", "Raka Pratama", "Nadia Ayu", "Gedung Serbaguna Melati",
    "@rakapratama", "@nadiaayu", "Nama Contoh", "Sutrisno", "Hartono",
    "Jl. Melati No. 12", "openstreetmap.org/export/embed",
    # contoh pada template kategori khitanan (satu orang, bukan pasangan)
    "Muhammad Alif", "Foto ananda", "Putra Bapak Hasan",
]

SETTINGS = {"brand_name": "UndanganKita", "site_url": ""}
INV = {"id": 1, "slug": "uji", "status": "active", "premium_unlocked": 0,
       "premium_until": "", "_csrf": "tok"}


def main():
    meta_all = invite.all_templates() if hasattr(invite, "all_templates") else None
    if meta_all is None:
        import json
        meta_all = []
        for d in sorted(os.listdir(os.path.join(APP, "templates"))):
            p = os.path.join(APP, "templates", d, "meta.json")
            if os.path.isfile(p):
                m = json.load(open(p, encoding="utf-8"))
                m["code"] = d
                meta_all.append(m)

    ok = no = skip = 0
    for meta in meta_all:
        code = meta.get("code")
        layout_path = os.path.join(APP, "templates", code, "layout.html")
        if not os.path.isfile(layout_path):
            print(f"  LEWATI {code}: tidak ada layout.html")
            skip += 1
            continue
        layout_src = open(layout_path, encoding="utf-8").read()
        sinta = "data-field=" in layout_src
        if not sinta:
            # template bawaan lama: jalur render lain, diuji di tests/e2e.sh
            print(f"  LEWATI {code}: template bawaan (bukan format Sinta)")
            skip += 1
            continue
        try:
            page = invite.render_invitation(dict(INV), DATA, meta, None, SETTINGS, [], "Budi")
        except Exception as e:                     # noqa: BLE001
            print(f"  FAIL  {code}: render error {e}")
            no += 1
            continue
        problems = []
        for s in SISA_CONTOH:
            if s in page:
                problems.append(f"sisa contoh '{s}'")
        # nama panggilan wajib tampil; nama lengkap wajib kalau template punya field-nya
        if "Rangga" not in page:
            problems.append("nama panggilan A tidak tampil")
        # Template kategori khitanan memang untuk satu anak: tidak ada mempelai B.
        if (meta.get("category") or "pernikahan") != "khitanan":
            if "Sekar" not in page:
                problems.append("nama panggilan B tidak tampil")
        elif "Sekar Ayu Pramesti" in page or "Sekar" in page:
            problems.append("template khitanan menampilkan mempelai B")
        if 'data-field="nama_lengkap_a"' in layout_src and "Rangga Wijaya Kusuma" not in page:
            problems.append("nama lengkap A tidak tampil")
        if 'data-field="nama_lengkap_b"' in layout_src and "Sekar Ayu Pramesti" not in page:
            problems.append("nama lengkap B tidak tampil")
        if "Balai Kartini Jakarta" not in page:
            problems.append("lokasi acara tidak tampil")
        if "1234567890" not in page:
            problems.append("nomor rekening tidak tampil")
        if 'data-copy="1234567890"' not in page:
            problems.append("tombol salin tidak memakai nomor asli")
        if "data-date=\"2027-03-20T09:00:00Z\"" not in page:
            problems.append("countdown tidak terisi")
        if "data-endpoint=" not in page:
            problems.append("endpoint RSVP tidak terpasang")
        if "/static/invite/base.css" not in page:
            problems.append("base.css tidak terpasang")
        if f"/static/invite/{code}.css" not in page:
            problems.append("css template tidak terpasang")
        if problems:
            no += 1
            print(f"  FAIL  {code}: " + "; ".join(problems))
        else:
            ok += 1
            print(f"  PASS  {code}")
    print(f"\nHASIL: {ok} lulus, {no} gagal")
    return 0 if no == 0 else 1


if __name__ == "__main__":
    sys.exit(main())

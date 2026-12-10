#!/usr/bin/env python3
"""Cek shell dashboard: sidebar kiri + item aktif, untuk admin & pengguna.

Merender layout_page() langsung (tanpa HTTP, tanpa ubah data) lalu memeriksa:
  - ada <aside class="sidebar"> dan nav vertikal .side-nav
  - link yang `active` dapat class "on" + aria-current="page"
  - topbar + hamburger + scrim ada (drawer < 900px)
  - tidak ada kelas tema gelap lama, dan CSS memuat palet terang

Jalankan: python3 tests/cek_shell.py
Exit code 0 = semua lulus.
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
sys.path.insert(0, ROOT)

from ukita import core  # noqa: E402

lulus = gagal = 0


def cek(nama, kondisi, detail=""):
    global lulus, gagal
    if kondisi:
        lulus += 1
        print(f"  PASS  {nama}")
    else:
        gagal += 1
        print(f"  FAIL  {nama}   ({detail})")


ADMIN = {"name": "Admin Uji", "role": "admin", "_csrf": "tok-admin"}
USER = {"name": "Sari Uji", "role": "user", "_csrf": "tok-user"}
RES = {"name": "Resel Uji", "role": "reseller", "_csrf": "tok-res"}

html_admin = core.layout_page("Ringkasan admin", "<p>isi</p>", ADMIN, active="/admin")
html_user = core.layout_page("Undangan Saya", "<p>isi</p>", USER, active="/dashboard")
html_res = core.layout_page("Reseller", "<p>isi</p>", RES, active="/reseller")

for nama, h, aktif in (("admin", html_admin, "/admin"),
                       ("pengguna", html_user, "/dashboard"),
                       ("reseller", html_res, "/reseller")):
    cek(f"{nama}: <aside class=\"sidebar\"> ada", '<aside class="sidebar"' in h)
    cek(f"{nama}: nav vertikal .side-nav ada", 'class="side-nav"' in h)
    cek(f"{nama}: topbar + hamburger ada", 'class="topbar"' in h and 'class="hamburger"' in h)
    cek(f"{nama}: scrim drawer ada", 'class="scrim"' in h)
    cek(f"{nama}: link aktif ber-class on",
        f'<a href="{aktif}" class="on"' in h, "class on tidak ketemu")
    cek(f"{nama}: link aktif aria-current=page",
        f'<a href="{aktif}" class="on" aria-current="page"' in h)
    cek(f"{nama}: tombol Keluar + csrf ada", "Keluar" in h and "tok-" in h)

# Menu yang harus ada di tiap peran
for path, label in (("/admin/payments", "Verifikasi"), ("/admin/users", "Pengguna"),
                    ("/admin/settings", "Harga &amp; Setting")):
    cek(f"admin: menu {label} ada", f'href="{path}"' in html_admin)
cek("pengguna: menu Tagihan ada", 'href="/dashboard/billing"' in html_user)
cek("pengguna biasa: tidak lihat menu admin", 'href="/admin"' not in html_user)
cek("reseller: menu Reseller ada", 'href="/reseller"' in html_res)

# Hanya satu item aktif per halaman
cek("admin: hanya satu item aktif", html_admin.count('class="on" aria-current="page"') == 1,
    f"jumlah={html_admin.count('class=\"on\" aria-current=\"page\"')}")
cek("pengguna: hanya satu item aktif", html_user.count('class="on" aria-current="page"') == 1)

# Tanpa login tetap header biasa, bukan sidebar
html_plain = core.layout_page("Masuk", "<p>form</p>", None)
cek("tanpa login: tidak ada sidebar", '<aside class="sidebar"' not in html_plain)
cek("tanpa login: header .top ada", 'class="top"' in html_plain)

# CSS: palet terang + reduced motion
with open(os.path.join(ROOT, "static", "app.css"), encoding="utf-8") as f:
    css = f.read()
cek("CSS: latar halaman terang #f7f8fa", "--bg:#f7f8fa" in css)
cek("CSS: aksen emas gelap #a8813c", "--accent:#a8813c" in css)
cek("CSS: sidebar putih + border", "background:var(--surface);border-right:1px solid var(--border)" in css)
cek("CSS: drawer < 900px", "max-width:899px" in css and "translateX(-100%)" in css)
cek("CSS: animasi rise/fade", "@keyframes rise" in css and "@keyframes fade" in css)
cek("CSS: prefers-reduced-motion mematikan animasi",
    "prefers-reduced-motion: reduce" in css and "animation:none !important" in css)
cek("CSS: tidak ada warna gelap lama", "#0f1115" not in css and "#d9b45b" not in css)

print(f"\nHASIL: {lulus} lulus, {gagal} gagal")
sys.exit(1 if gagal else 0)
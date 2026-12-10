# Panduan modifikasi — UndanganMudah v1

Isi paket ini adalah kode aplikasi yang sekarang jalan di https://undanganmudah.my.id,
apa adanya. Tidak ada yang disembunyikan dan tidak ada dependensi luar: Python murni
+ SQLite. Tidak perlu `pip install`, tidak perlu Node.

## 1. Cara menjalankan di komputer sendiri

Butuh Python 3.9 atau lebih baru (`python3 --version`).

```
cd undangan-mudah
python3 app.py serve 8090
```

Buka http://localhost:8090

- `app.py init`   — siapkan database kalau mau mulai dari kosong
- `app.py serve`  — jalankan server (default port 8090, bisa diatur lewat PORT/HOST)
- `app.py backup` — backup database manual

Login admin memakai email + kata sandi yang kamu pakai sekarang di situs.
Database yang ikut di paket ini adalah salinan data saat paket dibuat
(akun, undangan, dan pengaturan), jadi kamu bisa langsung masuk dan mencoba.
Kalau lupa sandi:

```
python3 tools/set_password.py --email penasarungan9@gmail.com --password sandibaru --role admin --name Aliv
```

Kalau mau database bersih: hapus `data/undangan.db` lalu `python3 app.py init`
(password admin diambil dari env `SI_SECRET_PASSWORD`, kalau kosong dibuat acak
dan disimpan di `data/admin_password.txt`).

## 2. Peta file — mau ubah X, sentuh Y

| Mau ubah | File |
|---|---|
| Halaman depan (landing) | `ukita/views_public.py` (fungsi `landing`) |
| Halaman undangan tamu `/u/<slug>` | `ukita/views_public.py` + `static/invite/` |
| Dashboard pengguna | `ukita/views_user.py` |
| Dashboard admin | `ukita/views_admin.py` |
| Layout halaman, sidebar, header | `ukita/core.py` (fungsi `layout_page`) |
| Warna, ukuran, animasi | `static/app.css` |
| Template undangan | folder `templates/<kode>/` (satu folder = satu template) |
| Daftar route/URL | `app.py` (fungsi `build_router`) |
| Skema database | `ukita/db.py` |
| Logika template + harga/paket | `ukita/invite.py`, `ukita/plans.py` |
| Nama brand | `ukita/brand.py` |

Setelah mengubah `static/app.css`, versi cache otomatis ikut berubah (sudah ada
cache-busting `?v=`), jadi cukup refresh biasa. Kalau browser masih memaksa versi
lama: Ctrl+Shift+R.

## 3. Struktur template undangan

Satu template = satu folder di `templates/`, isinya `template.json` (nama, kategori,
status gratis/premium) dan `index.html` (markup undangan, memakai variabel yang
disediakan `ukita/invite.py`). Untuk menambah template: salin satu folder, ganti
kodenya, lalu di dashboard admin buka **Template → Sinkronkan**. Tidak perlu
menyentuh kode.

## 4. Yang TIDAK ikut di paket ini

- `tools/` besar (binary cloudflared, skrip render screenshot) — bukan bagian aplikasi.
  Yang ikut hanya `tools/set_password.py` dan `tools/buat_demo.py`.
- `pratinjau/` (gambar pratinjau hasil render), `backups/` (cadangan otomatis),
  file log, dan `data/admin_password.txt`.
- Token tunnel Cloudflare dan kata sandi tidak pernah ditulis di dalam kode.

## 5. Catatan penting

- Di server produksi sekarang, aplikasi ini jalan di dalam container Hermes dan
  domain diarahkan lewat Cloudflare Tunnel. Jadi kalau kamu mengubah kode di
  komputer sendiri, situs live TIDAK ikut berubah. Perubahan baru masuk ke situs
  setelah kode di server diperbarui (itu pekerjaan Bima, tinggal bilang).
- Kalau kamu menjalankan versi modifan di komputer dan ingin orang lain melihatnya,
  perlu hosting sendiri (VPS) — itu keputusan terpisah.
- Folder `deploy/` berisi Dockerfile + docker-compose kalau nanti mau pasang di VPS
  sendiri.

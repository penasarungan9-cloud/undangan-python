# Cara menjalankan & mencoba UndanganKita v1

Belum ada domain, belum dirilis. Semua jalan di komputer server ini saja.

Mau buka dari browser laptop/HP? Baca **CARA-BUKA-DARI-BROWSER.md** (tiga cara:
SSH tunnel, tunnel publik sementara yang butuh izin, atau rilis permanen).
Ringkasnya: `bash tools/buka-akses.sh lan` lalu `ssh -N -L 8090:172.16.167.2:8090 <user>@<ip-server>`.

## Jalankan

```
cd /opt/data/kantor/staff/bima/undangan-v1
python3 app.py init        # sekali saja: siapkan DB, template, akun admin
python3 app.py serve 8090  # jalankan server di http://127.0.0.1:8090
```

Password admin ada di `data/admin_password.txt` (mode 600) dan bisa ditimpa lewat env
`SI_SECRET_PASSWORD` sebelum `init`. Email admin default: `admin@undangankita.local`
(ubah lewat env `UKITA_ADMIN_EMAIL`).

Lain-lain:

```
python3 app.py backup      # backup DB manual ke backups/
python3 app.py serve 8100  # jalan di port lain
UKITA_DB=/tmp/uji.db python3 app.py init   # DB terpisah (untuk tes)
```

## Alur coba cepat (5 menit, di browser lokal)

Paling cepat tanpa daftar akun: buka `http://127.0.0.1:8090/u/contoh-pratinjau`
(undangan contoh, semua isi berlabel "(contoh)"; buat ulang dengan
`python3 tools/buat_demo.py`, hapus dengan `python3 tools/buat_demo.py --hapus`).

Kalau mau coba alur lengkap sebagai user:

1. Buka `http://127.0.0.1:8090/` → landing (harga tampil "belum diatur", itu memang disengaja).
2. Klik Daftar → buat akun → masuk dashboard "Undangan Saya".
3. "Buat undangan" → pilih template (15 desain: 3 gratis + 12 premium; 5 template lama ada di
   urutan paling belakang sebagai cadangan).
4. Isi data mempelai/acara, upload foto utama, galeri, QRIS, musik (file atau link YouTube),
   isi nomor rekening → Simpan.
5. Klik "Aktifkan" → buka link `/u/<slug>` (tambahkan `?to=Nama Tamu` untuk sapaan personal).
6. Coba RSVP + ucapan di halaman undangan → ucapan langsung tampil.
7. Template premium: undangan terkunci (402) sampai admin verifikasi bukti transfer.
8. Login admin → `/admin/payments` → setujui bukti transfer → undangan premium aktif.
9. `/admin/settings`: ubah nama brand, tagline, harga, rekening. Perubahan langsung terlihat
   di landing dan watermark undangan, tanpa mengubah kode.
10. `/admin/plans`: bikin paket akun (harga + masa aktif + kuota undangan) — model jual kedua.
11. `/admin/resellers`: jadikan user sebagai reseller, isi saldo kredit, lalu user itu bisa
    bikin undangan berbrand sendiri.

## Pasang template baru (buat Sinta)

**15 desain final dari Sinta sudah terpasang** lewat `python3 tools/pasang_template_sinta.py`
(sumber: `/opt/data/kantor/staff/sinta/template-undangan`). Folder hasil salinan ada di
`templates/<kode>/layout.html` + `meta.json`, CSS di `static/invite/<kode>.css`.

Untuk desain baru, buat folder `templates/<kode-baru>/` berisi:

- `meta.json` — wajib:
  ```json
  {"name": "Nama Cantik", "category": "pernikahan", "is_premium": true, "sort": 30,
   "palette": {"bg": "#14110f", "surface": "#1f1b18", "text": "#f2ece4", "muted": "#b9aa97",
               "accent": "#c9a227", "accent_text": "#1a1508",
               "font_head": "'Cormorant Garamond', Georgia, serif",
               "font_body": "'Inter', system-ui, sans-serif"}}
  ```
  `category`: `pernikahan` | `syari` | `khitanan` (bebas, dipakai untuk label).
- `layout.html` — opsional. Kalau tidak ada, dipakai `templates/_base/layout.html`.
  Layout kustom harus memuat placeholder berikut (huruf besar):
  `{{PAGE_TITLE}} {{META_DESC}} {{THEME_CSS}} {{COVER_HTML}} {{COUNTDOWN_HTML}} {{COUPLE_HTML}}
  {{EVENT_HTML}} {{MAP_HTML}} {{GALLERY_HTML}} {{ENVELOPE_HTML}} {{MUSIC_HTML}} {{QUOTE_HTML}}
  {{RSVP_HTML}} {{WATERMARK_HTML}} {{BRAND_HTML}}`

Lalu login admin → `/admin/templates` → tombol sinkron. Template langsung muncul di pilihan user.
Tidak perlu mengubah kode Python sama sekali.

## Tes

```
UKITA_DB=/tmp/uji.db python3 app.py init
UKITA_DB=/tmp/uji.db python3 app.py serve 8110 &
UKITA_DB=/tmp/uji.db bash tests/e2e.sh http://127.0.0.1:8110
python3 tests/cek_15_template.py                    # render 15 desain, cek sisa teks contoh
UKITA_DB=/tmp/uji.db bash tests/template-sinta.sh http://127.0.0.1:8110   # alur nyata pakai desain Sinta
```

Harus keluar `HASIL: ... lulus, 0 gagal`. Selalu pakai `UKITA_DB` terpisah supaya data kerja
tidak tercampur data uji.

## Sebelum ini boleh dilihat publik (nunggu izin Pak Aliv)

- Isi setting dulu: harga premium/reseller, rekening + QRIS platform, nama brand final.
- Pasang nginx + HTTPS (Let's Encrypt), jalankan `app.py serve` di belakang proxy.
- Status domain & cara mengaktifkannya: lihat `DOMAIN-STATUS.md` (cek otomatis:
  `bash tools/siap-domain.sh`, aktifkan: `bash tools/siap-domain.sh --aktifkan`).
- Isi `site_url` di `/admin/settings` (mis. `https://namadomain.id`) supaya tombol salin link
  memberi URL absolut dan halaman undangan punya `og:url`/`og:image` untuk preview WhatsApp.
  Selama kosong, semua link tetap path relatif `/u/<slug>` (sudah diuji dua arah).
- Backup harian: pastikan cron memanggil `python3 app.py backup` dan salinannya keluar server.

## Ganti nama brand (kalau nama final sudah diputuskan)

```bash
python3 tools/ganti-brand.py --lihat                                  # lihat setting sekarang
python3 tools/ganti-brand.py --nama "UndanganPraktis" --tagline "..." # ganti nama + tagline
python3 tools/ganti-brand.py --url https://namadomain.id              # isi setelah domain aktif
```

Tanpa ubah kode dan tanpa deploy. Selama `site_url` kosong, link undangan tetap path relatif `/u/<slug>`.

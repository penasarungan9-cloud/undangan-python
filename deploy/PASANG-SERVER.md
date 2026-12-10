# Panduan pasang ke server (BELUM dijalankan — nunggu domain & keputusan Arga)

Semua langkah di bawah **belum aku kerjakan** karena belum ada domain, belum ada VPS, dan
pembelian harus lewat approval. Dokumen ini supaya begitu disetujui, pemasangan tinggal ikut urutan.

Berkas contoh: `deploy/nginx-undangankita.conf.example`, `deploy/undangankita.service.example`.
Keduanya **belum divalidasi** dengan `nginx -t` / `systemd-analyze` karena nginx dan systemd
tidak terpasang di mesin kerja ini. Validasi saat dipasang.

## 0. Yang harus sudah ada

- Domain sudah dibeli dan DNS A-record mengarah ke IP VPS.
- VPS dengan Python 3.10+ (v1 tidak butuh paket pip apa pun).
- Nama brand final dari Pak Aliv (dipakai di setting, bukan di kode).

## 1. Siapkan server

```
sudo adduser --system --group --home /srv/undangankita ukita
sudo mkdir -p /srv/undangankita && sudo chown ukita:ukita /srv/undangankita
# salin isi folder undangan-v1 ke /srv/undangankita (tanpa data/backups dari mesin kerja)
```

## 2. Inisialisasi

```
cd /srv/undangankita
sudo -u ukita SI_SECRET_PASSWORD='<password admin kuat>' python3 app.py init
sudo -u ukita python3 app.py backup      # pastikan folder backups/ bisa ditulis
```

## 3. Service

```
sudo cp deploy/undangankita.service.example /etc/systemd/system/undangankita.service
sudo nano /etc/systemd/system/undangankita.service   # ganti RUN_USER -> ukita
sudo systemctl daemon-reload && sudo systemctl enable --now undangankita
curl -s http://127.0.0.1:8090/healthz
```

## 4. nginx + HTTPS

```
sudo apt install nginx certbot python3-certbot-nginx
sudo cp deploy/nginx-undangankita.conf.example /etc/nginx/sites-available/undangankita
sudo nano /etc/nginx/sites-available/undangankita    # ganti DOMAIN_ANDA
sudo ln -s /etc/nginx/sites-available/undangankita /etc/nginx/sites-enabled/
sudo nginx -t && sudo systemctl reload nginx
sudo certbot --nginx -d DOMAIN_ANDA                  # pilih redirect 80 -> 443
```

## 5. Setelah HTTPS hidup

1. Login admin → `/admin/settings`: isi `site_url` = `https://DOMAIN_ANDA`, nama brand final,
   harga premium/reseller (angka dari Pak Aliv, jangan dikarang), rekening + QRIS resmi.
2. Cek tombol "Salin link" sekarang memberi URL absolut dan halaman undangan punya `og:url`.
3. Uji dari HP: buka `/u/<slug>`, coba RSVP, coba preview link di WhatsApp.
4. Isi paket akun di `/admin/plans` kalau harga sudah diputuskan.

## 6. Backup

Aplikasi sudah backup otomatis saat start (sekali per hari). Tambahkan cron sebagai lapis kedua
dan salin keluar server:

```
# crontab -u ukita -e
15 2 * * * cd /srv/undangankita && /usr/bin/python3 app.py backup >> logs/backup.log 2>&1
```

## 7. Yang belum ada di v1 (jangan diklaim ada)

- Belum ada payment gateway (transfer manual + verifikasi admin).
- Belum ada email/WA otomatis.
- Belum ada multi-server/Postgres; SQLite satu file cukup untuk beban v1.
- Watermark brand kecil tetap muncul di undangan gratis (memang desain, bukan bug).
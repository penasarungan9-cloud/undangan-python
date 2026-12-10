# Deploy UndanganKita v1 sebagai SERVICE SENDIRI di Easypanel

Paket ini dibuat untuk pilihan Pak Aliv: **opsi (b)** — app undangan jadi service
sendiri di Easypanel, terpisah dari service Hermes, dengan domain `undanganmudah.my.id`.

Isi folder `deploy/`:

| File | Gunanya |
|---|---|
| `Dockerfile` | Resep image: python:3.12-slim, user non-root, HOST=0.0.0.0, PORT=8090, healthcheck `/healthz`, init kalau DB belum ada lalu serve. |
| `.dockerignore` | Mencegah data/DB/password/log/uploads ikut ke image. |
| `docker-compose.yml` | Satu service + 3 volume persisten + env + restart policy. |
| `DEPLOY-EASYPANEL.md` | Dokumen ini. |
| `SIAP-REPO/` | Salinan bersih (kode + template + Dockerfile + README + .gitignore) yang siap di-push begitu repo git ada. |
| `BUKTI-DEPLOY.md` | Apa yang sudah diuji nyata di mesin ini dan apa yang belum bisa diuji. |

Tambahan: ada `.dockerignore` di root app (`undangan-v1/.dockerignore`, isinya sama)
karena `docker build -f deploy/Dockerfile .` membaca `.dockerignore` dari **root context**,
bukan dari folder `deploy/`. File lama `deploy/PASANG-SERVER.md`,
`deploy/nginx-*.example`, `deploy/undangankita.service.example` adalah rencana
instalasi manual (VPS + nginx + systemd) — **tidak dipakai** lagi untuk jalur Easypanel,
disimpan hanya sebagai riwayat.

Yang **belum** dilakukan dan tidak akan dilakukan tanpa izin: bikin repo GitHub,
push kode, daftar registry, beli/atur domain, dan deploy ke VPS.

---

## 1. SATU KEPUTUSAN YANG HARUS PAK ALIV AMBIL: sumber kode untuk build

Easypanel tidak bisa build dari folder di laptop — dia butuh **repo git** atau
**image jadi dari registry**. Dua jalan:

### Opsi A — repo GitHub (SARANKU)

- Easypanel → App service → Source: **GitHub** → pilih repo + branch → Dockerfile.
- Setiap push = bisa redeploy. Riwayat versi jelas, gampang rollback.
- **Gratis.** Repo privat juga gratis.
- Yang dibutuhkan dari Pak Aliv:
  1. Bikin repo kosong di GitHub (nama bebas, mis. `undangan-mudah`), **privat**.
  2. Di Easypanel: Settings → **GitHub** → connect akun GitHub (Easypanel kasih
     langkah OAuth/deploy key, sekali saja).
  3. Kasih aku akses push (atau Pak Aliv yang push isi `SIAP-REPO/` — filenya sudah siap).
- Tidak butuh Docker di komputer siapa pun.

### Opsi B — image dari registry (Docker Hub / GHCR)

- Kode di-build **di komputer lain** jadi image, image di-push ke registry,
  Easypanel tinggal `pull` image itu.
- Cocok kalau nanti build dipindah ke CI.
- **Kelemahannya sekarang:** harus ada mesin dengan Docker untuk `docker build`
  dan `docker push` (mesin kerja yang aku pakai tidak punya Docker), plus akun
  registry + token. Jadi ada 1 langkah tambahan dan 1 akun tambahan.
- Yang dibutuhkan dari Pak Aliv: akun Docker Hub (gratis untuk repo publik;
  1 repo privat gratis) atau GHCR, plus token push.

**Saranku: Opsi A (GitHub privat).** Paling murah, paling sedikit akun,
dan Easypanel bisa langsung build. Opsi B baru masuk akal kalau nanti
build-nya mau diotomatiskan CI.

> Setelah Pak Aliv memilih, langkah persisnya ada di bagian 2 (Opsi A) atau
> bagian 3 (Opsi B). Kalau Pak Aliv pilih A, cukup kasih tahu nama repo-nya —
> aku push isi `SIAP-REPO/` (atau Pak Aliv push sendiri, isinya sudah bersih).

---

## 2. Opsi A — langkah persis dengan repo GitHub

### 2a. Isi repo (dari sisi kita)

Isi `SIAP-REPO/` di-push sebagai isi root repo (bukan subfolder):

```
app.py  ukita/  templates/  static/  Dockerfile  .dockerignore  docker-compose.yml  README.md  .gitignore
```

Tanpa `data/`, `uploads/`, `backups/`, `*.log`, `*.md` panduan lama, `tests/`, `tools/`.

### 2b. Bikin service di Easypanel

1. Easypanel → project (mis. `undangan`) → **+ Service** → **App**.
2. Nama service: `undangan-mudah`.
3. Tab **Source**:
   - Source: **GitHub**
   - Repository: repo dari langkah 2a, Branch: `main`
   - Build: **Dockerfile**, Dockerfile path: `Dockerfile` (root repo)
4. Tab **Environment** — isi env (lihat bagian 4).
5. Tab **Domains** — isi form domain (bagian 5).
6. **Deploy**. Build pertama ±1–3 menit (image kecil, tanpa pip install).

### 2c. Update versi berikutnya

Push ke `main` → tombol **Deploy** di Easypanel (atau aktifkan auto-deploy).
Data lama tidak tersentuh karena ada di volume, bukan di image.

---

## 3. Opsi B — langkah persis dengan image registry

Di mesin yang **ada Docker-nya** (bukan mesin kerjaku):

```
cd <folder yang isinya app.py, ukita/, templates/, static/, Dockerfile>
docker build -f Dockerfile -t <user>/undangan-v1:1.0 .
docker push <user>/undangan-v1:1.0
```

Lalu Easypanel → + Service → App → Source: **Docker Image** →
`<user>/undangan-v1:1.0` → isi env → domain → Deploy.
Kalau repo privat: tambahkan registry credential di Easypanel (Settings → Registry).

---

## 4. Env yang wajib diisi di service

| Env | Nilai | Kenapa |
|---|---|---|
| `SI_SECRET_PASSWORD` | password admin pilihan Pak Aliv (min. 12 karakter) | Password login admin. Kalau kosong, app bikin password acak dan menaruhnya di `data/admin_password.txt` di dalam volume — tetap jalan, tapi lebih rapi kalau diisi di panel. **Jangan ditaruh di git.** |
| `PORT` | `8090` | Port app. Harus sama dengan Destination Port di domain. |
| `HOST` | `0.0.0.0` | Wajib. Kalau `127.0.0.1`, traefik Easypanel tidak bisa masuk dan hasilnya 502. |
| `UKITA_ADMIN_EMAIL` | `admin@undangankita.local` (default) | Email akun admin. Boleh diganti. |

Catatan: password dari env hanya dipakai saat akun admin **dibuat pertama kali**.
Kalau nanti ganti `SI_SECRET_PASSWORD`, password admin di DB tidak ikut berubah
(ganti lewat halaman admin). Jadi simpan nilainya baik-baik.

---

## 5. Form Add Domain (persis)

Easypanel → service `undangan-mudah` → tab **Domains** → **Add Domain**:

| Kolom | Isi |
|---|---|
| Host | `undanganmudah.my.id` |
| Path | `/` |
| Destination Port | `8090` |
| HTTPS | **aktif** (Let's Encrypt) |

Prasyarat di luar panel:
- DNS: record **A** `undanganmudah.my.id` → IP VPS. (Kalau pakai `www`, tambah A/CNAME `www` juga.)
- Port 80 dan 443 VPS harus terbuka (Let's Encrypt butuh 80 untuk verifikasi).
- Tunggu propagasi DNS (bisa 5–60 menit) **sebelum** minta sertifikat, kalau tidak HTTPS gagal terbit.

---

## 6. Verifikasi setelah service hidup

Urut dari yang paling murah:

1. **Sehat dari dalam VPS** (lewat SSH):
   ```
   curl -s -o /dev/null -w "%{http_code}\n" http://127.0.0.1:8090/healthz
   ```
   Harus `200`. Kalau ini gagal, masalahnya di container, bukan domain.
2. **Lewat domain:**
   ```
   curl -s https://undanganmudah.my.id/healthz
   ```
   Harus `{"ok": true, "time": "..."}` dengan kode 200.
3. **Landing page:** buka `https://undanganmudah.my.id/` di browser HP — harus
   tampil halaman jualan (judul "Undangan digital · UndanganMudah"), bukan 502/404.
4. **Login admin:** `https://undanganmudah.my.id/login` → masuk pakai
   `admin@undangankita.local` + `SI_SECRET_PASSWORD` → harus mendarat di `/admin`
   dan tidak ada peringatan sertifikat.
5. **Data lama ikut (kalau DB dipindah):** buka undangan yang sudah ada
   (contoh di DB sekarang: `https://undanganmudah.my.id/u/contoh-pratinjau`),
   pastikan nama mempelai dan template tampil. Jumlah undangan bisa dicek di `/admin`.
6. **Upload masih jalan:** di dashboard, upload 1 foto kecil → harus muncul.
   Ini membuktikan volume `uploads/` benar-benar writable.

Kalau langkah 1 `200` tapi langkah 2 gagal: masalah domain/DNS/HTTPS, bukan app.

---

## 7. Memindahkan data lama (DB, password, uploads) ke volume baru

Data lama ada di mesin ini:
`data/undangan.db` (DB, mode WAL), `data/admin_password.txt`, `uploads/` (2,2 MB).

**Penting:** DB pakai WAL, jadi **jangan copy saat app sedang menulis**.
Urutannya: stop dulu → copy → start.

1. Bikin backup bersih di mesin ini (aman, tanpa menghentikan apa pun):
   ```
   cd /opt/data/kantor/staff/bima/undangan-v1
   python3 -c "import sqlite3;s=sqlite3.connect('data/undangan.db');d=sqlite3.connect('deploy/undangan-restore.db');s.backup(d);d.close();print('ok')"
   ```
   Hasil: `deploy/undangan-restore.db` (satu file, WAL sudah digabung).
2. Copy ke VPS: `scp deploy/undangan-restore.db root@<IP-VPS>:/root/undangan-restore.db`
3. Di VPS, **stop service** dulu (Easypanel → service → Stop).
4. Cari nama volume: `docker volume ls | grep undangan` (biasanya
   `undangan_undangan_data` / `<project>_undangan_data`).
5. Masukkan DB ke volume:
   ```
   docker run --rm -v <nama-volume-data>:/data -v /root:/in alpine \
     sh -c "cp /in/undangan-restore.db /data/undangan.db && chown 10001:10001 /data/undangan.db && ls -l /data"
   ```
   (UID 10001 = user non-root di image. Kalau izin salah, app gagal buka DB.)
6. Uploads: `docker run --rm -v <nama-volume-uploads>:/up -v /root/uploads:/in alpine cp -a /in/. /up/`
   (atau `docker cp` ke container yang sedang stop — lebih ribet, cara volume di atas lebih aman).
7. Kalau **tidak** memakai `SI_SECRET_PASSWORD` di panel, ikut pindahkan
   `data/admin_password.txt` ke volume data dengan cara yang sama.
8. **Start** service → cek `/healthz` → cek `/u/contoh-pratinjau` dan `/admin`.
9. Kalau DB lama sudah masuk, jangan lupa: undangan lama tetap aktif, template
   sudah ada di image jadi otomatis terdaftar ulang saat boot.

Kalau mulai dari kosong (tanpa data lama): cukup Deploy, app otomatis
`init` dan bikin DB baru + password acak di `data/admin_password.txt`
(lihat log service kalau perlu).

---

## 8. Volume, backup, dan hal yang perlu dijaga

- Volume yang dipakai: `undangan_data` → `/app/data`, `undangan_uploads` → `/app/uploads`,
  `undangan_backups` → `/app/backups`.
- App sudah punya backup harian otomatis (ke `/app/backups`), tapi backup di VPS
  yang sama **bukan** backup sungguhan. Minimal seminggu sekali tarik keluar:
  ```
  docker run --rm -v <nama-volume-data>:/data -v /root:/out alpine \
    tar czf /out/undangan-$(date +%F).tar.gz -C /data .
  ```
  lalu `scp` ke komputer lain.
- **Templates ikut image** (bukan volume). Alasannya: template = aset program,
  dan app sudah men-sync ulang daftar template dari disk ke DB setiap boot
  (`invite.sync_templates`). Konsekuensinya: kalau suatu saat template diedit
  langsung di dalam container, editan itu hilang saat redeploy — perubahan
  template harus lewat kode/repo lalu deploy ulang.
- Redeploy/restart **tidak** menghapus `data/`, `uploads/`, `backups/` karena
  ketiganya volume, bukan isi image.

---

## 9. Kalau ada masalah

| Gejala | Penyebab umum | Cek |
|---|---|---|
| Build gagal "no such file app.py" | Dockerfile di-build dari folder yang salah | Context harus root repo (yang ada `app.py`). |
| 502 dari domain | App mati atau HOST bukan 0.0.0.0 | Log service; `curl 127.0.0.1:8090/healthz` di VPS. |
| Container restart terus | DB tidak bisa dibuka (izin) | Log: `unable to open database file` → `chown 10001:10001` file DB di volume. |
| Login admin ditolak | Password di DB beda dengan env | Pakai `data/admin_password.txt` di volume, atau reset lewat DB. |
| Upload hilang setelah deploy | `uploads/` tidak ter-mount | Cek volume di service. |
| HTTPS gagal terbit | DNS belum mengarah / port 80 tertutup | `dig undanganmudah.my.id`, buka port 80. |

---

## 10. Yang belum aku lakukan (jujur)

- `docker build` **belum** dijalankan: mesin kerjaku tidak punya Docker/docker.sock.
  Dockerfile dan compose ditulis berdasarkan kode nyata dan diuji logikanya
  (lihat `BUKTI-DEPLOY.md`), tapi build image pertama tetap harus terjadi di
  Easypanel/mesin ber-Docker.
- Belum ada repo GitHub, registry, domain, atau deploy apa pun. Tidak ada biaya keluar.
- Belum ada yang di-publish ke publik.

# BUKTI-DEPLOY — apa yang benar-benar diuji untuk paket deploy UndanganKita v1

Tanggal uji: 7 Desember 2026. Mesin uji: container kerja (Linux), **tanpa Docker daemon**.

Ringkas: **app-nya sudah terbukti jalan di HOST=0.0.0.0 dan DB lama tetap kebaca.**
**Image Docker-nya belum pernah di-build**, karena di mesin ini tidak ada Docker daemon
(lihat bagian "Yang belum bisa diuji"). Aku tidak mengarang hasil build.

---

## 1. Lingkungan uji (fakta, bukan asumsi)

```
$ python3 -V
Python 3.14.9
$ /usr/bin/python3.13 -V
Python 3.13.5
$ docker version
Client: 26.1.5+dfsg1 (API 1.45)
Cannot connect to the Docker daemon at unix:///var/run/docker.sock. Is the docker daemon running?
$ ls -l /var/run/docker.sock
ls: cannot access '/var/run/docker.sock': No such file or directory
```

Artinya: CLI `docker` ada, tapi **tidak ada daemon/socket** → `docker build` dan
`docker compose up` mustahil dijalankan di sini. Plugin `docker compose` juga tidak ada
(`docker compose config` balas `unknown shorthand flag: 'f'`), jadi YAML compose tidak
divalidasi oleh Docker — hanya dibaca manual.

Image target `python:3.12-slim`; runtime di sini 3.13.5/3.14.9. App murni stdlib,
jadi tidak ada API yang berubah antar 3.12–3.14, tapi versi 3.12 persisnya tetap
belum dieksekusi.

---

## 2. Uji A — DB lama, bind HOST=0.0.0.0 (bukti utama)

Perintah (DB asli disalin dulu supaya data kerja tidak tersentuh):

```
mkdir -p $S/a/data && cp data/undangan.db $S/a/data/undangan.db
UKITA_DB=$S/a/data/undangan.db SI_SECRET_PASSWORD=<uji> HOST=0.0.0.0 PORT=8199 python3 app.py serve
```

Hasil nyata:

```
server jalan di http://0.0.0.0:8199
/healthz               -> 200
/                      -> 200
/login                 -> 200
/u/contoh-pratinjau    -> 200
/admin                 -> 401        (belum login = benar, bukan error)

$ curl -s http://127.0.0.1:8199/healthz
{"ok": true, "time": "2026-12-07T14:02:17Z"}

$ curl -s http://127.0.0.1:8199/ | grep -o "<title>[^<]*</title>"
<title>Undangan digital · UndanganMudah</title>

$ curl -s http://127.0.0.1:8199/u/contoh-pratinjau | grep -o "Raka Pratama (contoh)\|Nadia Kusuma (contoh)"
Raka Pratama (contoh)
Nadia Kusuma (contoh)
```

Dua nama mempelai di atas **hanya ada di dalam DB lama** (data JSON undangan), bukan di
template atau kode. Jadi ini bukti DB lama benar-benar terbaca dari lokasi baru
(`UKITA_DB` diarahkan ke file salinan) — yaitu jalur yang sama dengan restore ke volume baru.

## 3. Uji B — DB belum ada: simulasi logika entrypoint container

Logika CMD di Dockerfile dijalankan apa adanya (path `/app/data/...` diganti path uji):

```
UKITA_DB=$S/b/data/undangan.db SI_SECRET_PASSWORD=<uji> HOST=0.0.0.0 PORT=8198 \
  sh -c 'if [ ! -f "$UKITA_DB" ]; then python3 app.py init; fi; exec python3 app.py serve'
```

Hasil nyata:

```
DB siap: .../b/data/undangan.db
Admin: admin@undangankita.local
server jalan di http://0.0.0.0:8198

$ ls -l $S/b/data/
-rw-r--r-- 1 hermes hermes 106496 undangan.db     (DB baru terbentuk dari init)
-rw-r--r-- 1 hermes hermes  32768 undangan.db-shm
-rw-r--r-- 1 hermes hermes      0 undangan.db-wal

/healthz     -> 200
/            -> 200
/login       -> 200

POST /login (admin) -> 303  redirect=http://127.0.0.1:8198/admin?ok=Halo%2C+Admin%21
GET /admin (bawa cookie sesi) -> 200
```

Ini membuktikan tiga hal sekaligus: cabang `init` benar-benar membuat DB saat DB belum ada,
server tetap bind ke 0.0.0.0, dan akun admin hasil init bisa login sampai masuk `/admin`.

Catatan teknis: DB memakai mode WAL (muncul file `-wal`/`-shm`). Karena itu di dokumen
deploy, restore DB **wajib** pakai `sqlite3 .backup` atau copy saat service berhenti —
bukan copy file mentah saat app jalan.

## 4. Uji C — paket `SIAP-REPO/` (isi yang akan di-push) dijalankan sendiri

Bukan folder kerja asli, tapi salinan bersih yang akan masuk git:

```
cd deploy/SIAP-REPO
SI_SECRET_PASSWORD=<uji> HOST=0.0.0.0 PORT=8197 python3 app.py init && ... app.py serve
```

Hasil nyata:

```
DB siap: .../deploy/SIAP-REPO/data/undangan.db
Backup harian: .../deploy/SIAP-REPO/backups/undangan-20261207-140418-auto.db
server jalan di http://0.0.0.0:8197

/healthz     -> 200
/            -> 200
/login       -> 200
/dashboard   -> 401        (belum login = benar)
```

Tambahan: `python3 -m py_compile app.py ukita/*.py` → lolos tanpa error, jadi tidak ada
file yang terpotong/rusak saat disalin.

Setelah tes, folder `data/`, `backups/`, `__pycache__` hasil tes **dihapus** dari
`SIAP-REPO/` supaya yang tersisa benar-benar bersih (69 file, 804 KB, 0 file DB/password/log).

## 5. Uji D — runtime 3.13.5 (paling dekat ke 3.12 di image)

```
/usr/bin/python3.13 app.py serve   (DB lama, HOST=0.0.0.0, PORT=8196)
/healthz               -> 200
/                      -> 200
/login                 -> 200
/u/contoh-pratinjau    -> 200
{"ok": true, "time": "2026-12-07T14:05:01Z"}
```

---

## 6. Yang BELUM bisa diuji (jujur, tanpa mengarang)

| Yang belum diuji | Kenapa | Risiko |
|---|---|---|
| `docker build` image | tidak ada Docker daemon/socket di mesin ini | Build pertama bisa gagal kalau ada salah ketik di Dockerfile. Risiko sudah ditekan: tidak ada `pip install`, tidak ada `apt-get`, user non-root pakai UID numerik (tidak bergantung `useradd`), dan base image `python:3.12-slim` resmi. Perbaikannya cepat (1 baris), tidak menyentuh data. |
| `docker compose up` | sama, plus plugin compose tidak terpasang | YAML compose belum divalidasi tool. Ditulis mengikuti skema standar (`services`/`volumes`), tapi validasi nyata terjadi di Easypanel/VPS. |
| Data selamat setelah restart container | butuh Docker untuk restart | Secara desain aman: `data/`, `uploads/`, `backups/` adalah volume, bukan isi image, dan `.dockerignore` memblokir ketiganya masuk image. Tapi belum dibuktikan dengan container nyata. |
| Izin non-root (UID 10001) di volume | butuh Docker | Sudah diantisipasi: folder dibuat + di-`chown` di Dockerfile, dan dokumen restore menyuruh `chown 10001:10001` untuk file DB yang di-copy. |
| HEALTHCHECK dieksekusi Docker | butuh daemon | Perintahnya sudah dites manual secara logika (urllib ke `/healthz` → 200) di Uji A–D. |
| Easypanel, domain `undanganmudah.my.id`, HTTPS Let's Encrypt | di luar container ini, dan belum ada repo/akun | Belum ada yang dikerjakan, tidak ada biaya keluar. |

## 7. Catatan teknis yang perlu diketahui

- **Tanpa pip install**: image tidak memasang Pillow, jadi kompresi foto otomatis tidak
  aktif (kode: `core.py` baris ~34, `from PIL import Image` di dalam `try/except`,
  fallback "file disimpan apa adanya"). Upload tetap jalan, hanya file tidak dikompres.
  Kalau nanti mau kompresi, tambah `RUN pip install --no-cache-dir Pillow` — tapi itu
  menambah ±40 MB image dan butuh jaringan saat build.
- **Templates ikut image** karena `invite.sync_templates` membaca folder `templates/` saat
  boot dan mendaftarkannya ke DB. Kalau template dijadikan volume, deploy baru tidak akan
  membawa template baru — jadi pilihan image disengaja.
- **`app.py serve` sudah memanggil `bootstrap()`** (init DB + sync template + seed admin),
  jadi entrypoint `init` di Dockerfile bersifat sabuk pengaman untuk deploy pertama,
  bukan satu-satunya jalur.
- **Port/host dari env**: `PORT` (default 8090) dan `HOST` (default 127.0.0.1). Dockerfile
  menetapkan `HOST=0.0.0.0`; kalau env di panel menimpanya jadi 127.0.0.1, hasilnya 502.
- **Service 8090 yang lama tetap hidup** setelah semua uji (dicek ulang: `/healthz` → 200).
  Uji-uji di atas memakai port 8196–8199 supaya tidak bentrok.

## 8. Cara mengulang uji ini

```
cd /opt/data/kantor/staff/bima/undangan-v1
S=$(mktemp -d) && mkdir -p "$S/data" && cp data/undangan.db "$S/data/"
UKITA_DB=$S/data/undangan.db HOST=0.0.0.0 PORT=8199 python3 app.py serve &
sleep 2 && curl -s -o /dev/null -w '%{http_code}\n' http://127.0.0.1:8199/healthz
```

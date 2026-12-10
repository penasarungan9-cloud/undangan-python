#!/usr/bin/env bash
# Uji end-to-end UndanganKita v1 lewat HTTP (curl). Tidak ada mock: server nyata.
# Pakai: bash tests/e2e.sh [base_url]
set -uo pipefail

BASE="${1:-http://127.0.0.1:8090}"
DIR="$(cd "$(dirname "$0")/.." && pwd)"
DB="${UKITA_DB:-$DIR/data/undangan.db}"
TMP="$(mktemp -d)"
J_USER="$TMP/user.jar"; J_USER2="$TMP/user2.jar"; J_ADMIN="$TMP/admin.jar"; J_RES="$TMP/res.jar"
ADMIN_PASS="${UKITA_ADMIN_PASSWORD:-$(cat "$DIR/data/admin_password.txt")}"
PW="RahasiaUji12345"   # password uji, bukan rahasia produksi
PASS=0; FAIL=0
STAMP="$(date +%s)"

ok()   { PASS=$((PASS+1)); printf '  PASS  %s\n' "$1"; }
no()   { FAIL=$((FAIL+1)); printf '  FAIL  %s   (%s)\n' "$1" "${2:-}"; }
check(){ if [ "$2" = "$3" ]; then ok "$1"; else no "$1" "dapat=$2 harap=$3"; fi; }
has()  { case "$2" in *"$3"*) ok "$1";; *) no "$1" "teks '$3' tidak ada";; esac; }
hasnt(){ case "$2" in *"$3"*) no "$1" "teks '$3' seharusnya tidak ada";; *) ok "$1";; esac; }
code() { curl -s -o /dev/null -w '%{http_code}' "$@"; }
csrf() { printf '%s' "$1" | grep -o 'name="_csrf" value="[^"]*"' | head -1 | sed 's/.*value="//;s/"$//'; }

echo "== 0. Halaman publik =="
body="$(curl -s "$BASE/")"; check "landing 200" "$(code "$BASE/")" 200
has "landing tidak memuat testimoni karangan" "$body" "belum dirilis"
has "landing menyebut harga belum diatur" "$body" "belum diatur"
check "healthz" "$(curl -s "$BASE/healthz" | grep -c '"ok": true')" 1
check "404 halaman tak dikenal" "$(code "$BASE/tidak-ada")" 404

echo "== 1. Daftar & login =="
EMAIL="uji$STAMP@contoh.test"
reg="$(curl -s -c "$J_USER" -b "$J_USER" -X POST "$BASE/register" \
  -d "name=Pemilik Uji&email=$EMAIL&password=$PW" -o /dev/null -w '%{http_code}')"
check "daftar user baru" "$reg" 303
dash="$(curl -s -b "$J_USER" "$BASE/dashboard")"
has "dashboard user tampil" "$dash" "Undangan Saya"
check "dashboard tanpa login ditolak" "$(code "$BASE/dashboard")" 401
check "password lemah ditolak" "$(code -X POST "$BASE/register" -d "name=X&email=x$STAMP@t.t&password=123")" 400
check "email duplikat ditolak" "$(code -X POST "$BASE/register" -d "name=Yanto&email=$EMAIL&password=$PW")" 409
check "login lagi (sesi baru)" "$(code -c "$J_USER" -X POST "$BASE/login" -d "email=$EMAIL&password=$PW")" 303
check "login password salah" "$(code -X POST "$BASE/login" -d "email=$EMAIL&password=salah-$PW")" 303
check "login tanpa akun" "$(code -X POST "$BASE/login" -d "email=tidakada@x.t&password=$PW")" 303

echo "== 2. Buat undangan gratis =="
newpage="$(curl -s -b "$J_USER" "$BASE/dashboard/new")"
tok="$(csrf "$newpage")"
[ -n "$tok" ] && ok "form baru punya token CSRF" || no "form baru punya token CSRF"
check "CSRF salah ditolak" "$(code -b "$J_USER" -X POST "$BASE/dashboard/new" \
  -d "title=Uji&template_code=pernikahan-klasik&_csrf=salah")" 403
LOC="$(curl -s -b "$J_USER" -X POST "$BASE/dashboard/new" \
  -d "title=Undangan Uji Coba $STAMP&template_code=pernikahan-klasik&_csrf=$tok" -D - -o /dev/null \
  | grep -i '^location:' | tr -d '\r')"
INV="$(printf '%s' "$LOC" | grep -o '/dashboard/i/[0-9]*' | grep -o '[0-9]*$')"
[ -n "$INV" ] && ok "undangan dibuat (id=$INV)" || no "undangan dibuat"
edit="$(curl -s -b "$J_USER" "$BASE/dashboard/i/$INV")"
has "editor menampilkan form data" "$edit" "Mempelai / yang diundang"
tok="$(csrf "$edit")"

echo "== 3. Isi data + upload =="
curl -s -b "$J_USER" -X POST "$BASE/dashboard/i/$INV/save" \
  --data-urlencode "_csrf=$tok" --data-urlencode "name_a=Aisyah" \
  --data-urlencode "name_b=Fajar" --data-urlencode "name_a_full=Aisyah Nur Fadhilah" \
  --data-urlencode "name_b_full=Muhammad Fajar Ramadhan" \
  --data-urlencode "name_a_parents=Putri Bapak Hasan & Ibu Fatimah" \
  --data-urlencode "name_b_parents=Putra Bapak Surya & Ibu Lestari" \
  --data-urlencode "event_label=Resepsi" --data-urlencode "event_dt_raw=2027-03-20T09:00" \
  --data-urlencode "event_time=09.00 - 14.00 WIB" \
  --data-urlencode "event_place=Balai Kartini, Jakarta Selatan" \
  --data-urlencode "akad_dt_raw=2027-03-20T07:00" --data-urlencode "akad_place=Masjid Al-Hikmah" \
  --data-urlencode "maps_query=Balai Kartini Jakarta Selatan" \
  --data-urlencode "quote_text=Dan di antara tanda-tanda kekuasaan-Nya..." \
  --data-urlencode "quote_source=QS. Ar-Rum: 21" \
  --data-urlencode "intro=Assalamualaikum, kami mengundang kamu ke acara pernikahan kami." \
  --data-urlencode "closing=Terima kasih atas doa dan kehadiranmu." \
  --data-urlencode "bank_0_name=BCA" --data-urlencode "bank_0_number=1234567890" \
  --data-urlencode "bank_0_holder=Aisyah Nur Fadhilah" -o /dev/null -w '' 
edit="$(curl -s -b "$J_USER" "$BASE/dashboard/i/$INV")"
has "data tersimpan (nama mempelai)" "$edit" "Aisyah"
has "rekening tersimpan" "$edit" "1234567890"

python3 - "$TMP" <<'PY'
import sys, os
from PIL import Image
d=sys.argv[1]
Image.new("RGB",(2400,1600),(180,140,60)).save(os.path.join(d,"foto1.jpg"),quality=95)
Image.new("RGB",(1200,1600),(40,80,120)).save(os.path.join(d,"foto2.png"))
Image.new("RGB",(900,900),(30,30,30)).save(os.path.join(d,"qris.png"))
with open(os.path.join(d,"lagu.mp3"),"wb") as f:
    f.write(b"ID3\x03\x00\x00\x00\x00\x00\x00" + b"\x00"*2048)
with open(os.path.join(d,"bukti.png"),"wb") as f:
    Image.new("RGB",(600,800),(250,250,250)).save(f,format="PNG")
with open(os.path.join(d,"virus.txt"),"wb") as f:
    f.write(b"bukan gambar")
PY
up=$(curl -s -b "$J_USER" -X POST "$BASE/dashboard/i/$INV/cover" -F "_csrf=$tok" -F "file=@$TMP/foto1.jpg" -o /dev/null -w '%{http_code}')
check "upload foto utama" "$up" 303
up=$(curl -s -b "$J_USER" -X POST "$BASE/dashboard/i/$INV/gallery" -F "_csrf=$tok" \
  -F "file=@$TMP/foto1.jpg" -F "file=@$TMP/foto2.png" -o /dev/null -w '%{http_code}')
check "upload 2 foto galeri" "$up" 303
up=$(curl -s -b "$J_USER" -X POST "$BASE/dashboard/i/$INV/qris" -F "_csrf=$tok" -F "file=@$TMP/qris.png" -o /dev/null -w '%{http_code}')
check "upload QRIS" "$up" 303
up=$(curl -s -b "$J_USER" -X POST "$BASE/dashboard/i/$INV/music-upload" -F "_csrf=$tok" -F "file=@$TMP/lagu.mp3" -o /dev/null -w '%{http_code}')
check "upload audio" "$up" 303
bad=$(curl -s -b "$J_USER" -X POST "$BASE/dashboard/i/$INV/cover" -F "_csrf=$tok" -F "file=@$TMP/virus.txt" -o /dev/null -w '%{http_code}')
check "file bukan gambar ditolak" "$bad" 303
edit="$(curl -s -b "$J_USER" "$BASE/dashboard/i/$INV")"
has "editor menampilkan QRIS terunggah" "$edit" "qrisprev"
dim="$(python3 -c "
from PIL import Image
import glob,os
p=sorted(glob.glob('$DIR/uploads/*.jpg'),key=os.path.getmtime)[0]
im=Image.open(p);print(max(im.size))")"
[ "$dim" -le 1600 ] && ok "foto dikompres otomatis (sisi terpanjang $dim px)" || no "foto dikompres otomatis" "$dim"

echo "== 4. Musik YouTube =="
curl -s -b "$J_USER" -X POST "$BASE/dashboard/i/$INV/music" -d "_csrf=$tok&music_type=youtube&music_youtube=https://youtu.be/dQw4w9WgXcQ" -o /dev/null
edit="$(curl -s -b "$J_USER" "$BASE/dashboard/i/$INV")"
has "link YouTube disimpan" "$edit" "dQw4w9WgXcQ"
check "link YouTube ngawur ditolak" "$(curl -s -b "$J_USER" -X POST "$BASE/dashboard/i/$INV/music" -d "_csrf=$tok&music_type=youtube&music_youtube=bukanlink" -o /dev/null -w '%{http_code}')" 303

echo "== 5. Aktifkan + halaman tamu =="
curl -s -b "$J_USER" -X POST "$BASE/dashboard/i/$INV/activate" -d "_csrf=$tok&" -o /dev/null
SLUG="$(python3 -c "
import sqlite3;print(sqlite3.connect('$DB').execute('select slug from invitations where id=$INV').fetchone()[0])")"
pub="$(curl -s "$BASE/u/$SLUG?to=Budi%20Santoso")"
check "halaman undangan publik 200" "$(code "$BASE/u/$SLUG")" 200
has "nama mempelai tampil" "$pub" "Aisyah"
has "sapaan tamu personal (?to=)" "$pub" "Budi Santoso"
has "countdown tampil" "$pub" "data-target="
has "peta embed" "$pub" "maps.google.com/maps?q="
has "tombol buka Google Maps" "$pub" "Buka di Google Maps"
has "galeri tampil" "$pub" "/media/"
has "amplop rekening tampil" "$pub" "1234567890"
has "QRIS tampil" "$pub" "Scan QRIS"
has "musik YouTube tampil" "$pub" "youtube.com/embed/dQw4w9WgXcQ"
has "watermark paket gratis" "$pub" "Dibuat dengan"
rsvptok="$(printf '%s' "$pub" | grep -o 'name="_csrf" value="[^"]*"' | head -1 | sed 's/.*value="//;s/"$//')"
r1=$(curl -s -o /dev/null -w '%{http_code}' -X POST "$BASE/u/$SLUG/rsvp" \
  -d "_csrf=$rsvptok&name=Budi Santoso&attendance=hadir&guests=2&message=Selamat ya, semoga langgeng!")
check "RSVP tersimpan (201)" "$r1" 201
r2=$(curl -s -X POST "$BASE/u/$SLUG/rsvp" -d "_csrf=salah&name=Hacker&attendance=hadir&guests=1&message=x")
case "$r2" in *"Token tidak valid"*) ok "RSVP dengan token salah ditolak";; *) no "RSVP dengan token salah ditolak" "$r2";; esac
r3=$(curl -s -X POST "$BASE/u/$SLUG/rsvp" -d "_csrf=$rsvptok&name=Andi&attendance=mungkin&guests=99&message=x")
case "$r3" in *"hadir atau tidak"*) ok "RSVP kehadiran tidak valid ditolak";; *) no "RSVP kehadiran tidak valid ditolak" "$r3";; esac
pub2="$(curl -s "$BASE/u/$SLUG")"
has "ucapan tamu tampil di halaman" "$pub2" "semoga langgeng"
has "tamu hadir tidak terhitung dobel" "$pub2" "2 orang diperkirakan datang"
check "undangan slug tak ada -> 404" "$(code "$BASE/u/tidak-ada-slug")" 404

echo "== 6. Gating premium + verifikasi bayar =="
newpage="$(curl -s -b "$J_USER" "$BASE/dashboard/new")"
tok="$(csrf "$newpage")"
PLOC="$(curl -s -b "$J_USER" -X POST "$BASE/dashboard/new" \
  -d "title=Undangan Premium $STAMP&template_code=premium-senja&_csrf=$tok" -D - -o /dev/null \
  | grep -i '^location:' | tr -d '\r')"
PID="$(printf '%s' "$PLOC" | grep -o '/dashboard/i/[0-9]*' | grep -o '[0-9]*$')"
PSLUG="$(python3 -c "
import sqlite3;print(sqlite3.connect('$DB').execute('select slug from invitations where id=$PID').fetchone()[0])")"
check "undangan premium belum bisa dibuka tamu (402)" "$(code "$BASE/u/$PSLUG")" 402
preview="$(curl -s -b "$J_USER" "$BASE/u/$PSLUG")"
has "pemilik dapat pratinjau + info terkunci" "$preview" "template premium belum terverifikasi"
check "aktivasi premium tanpa bayar ditolak (redirect)" "$(curl -s -b "$J_USER" -X POST "$BASE/dashboard/i/$PID/activate" -d "_csrf=$tok&" -o /dev/null -w '%{http_code}')" 303
paypage="$(curl -s -b "$J_USER" "$BASE/dashboard/billing")"
has "halaman tagihan muncul" "$paypage" "Unggah bukti transfer"
has "harga kosong: tombol bayar nonaktif" "$paypage" "Bayar per undangan (belum aktif)"
has "harga kosong: pesan hubungi admin" "$paypage" "Hubungi admin"
has "masa aktif premium bawaan 12 bulan" "$paypage" "12 bulan"
tokp="$(csrf "$paypage")"
PAY_BEFORE="$(python3 -c "
import sqlite3;print(sqlite3.connect('$DB').execute(\"select count(*) from payments where kind='invitation'\").fetchone()[0])")"
curl -s -b "$J_USER" -X POST "$BASE/dashboard/billing/pay" -F "_csrf=$tokp" \
  -F "invitation_id=$PID" -F "amount=150000" -F "note=Transfer BCA a.n. Uji" \
  -F "proof=@$TMP/bukti.png" -o /dev/null
PAY_AFTER="$(python3 -c "
import sqlite3;print(sqlite3.connect('$DB').execute(\"select count(*) from payments where kind='invitation'\").fetchone()[0])")"
check "bayar per undangan ditolak saat harga belum diatur" "$PAY_AFTER" "$PAY_BEFORE"

# Admin mengisi harga -> berlaku langsung tanpa deploy ulang
curl -s -c "$J_ADMIN" -X POST "$BASE/login" -d "email=admin@undangankita.local&password=$ADMIN_PASS" -o /dev/null
sp0="$(curl -s -b "$J_ADMIN" "$BASE/admin/settings")"; stok0="$(csrf "$sp0")"
has "form admin punya isian masa aktif premium" "$sp0" "premium_duration_months"
check "masa aktif 0 bulan ditolak" "$(curl -s -b "$J_ADMIN" -X POST "$BASE/admin/settings" \
  -d "_csrf=$stok0&premium_duration_months=0" -o /dev/null -w '%{http_code}')" 303
check "nilai masa aktif tidak berubah setelah input ditolak" "$(python3 -c "
import sqlite3;print(sqlite3.connect('$DB').execute(\"select value from settings where key='premium_duration_months'\").fetchone()[0])")" 12
curl -s -b "$J_ADMIN" -X POST "$BASE/admin/settings" \
  -d "_csrf=$stok0&price_premium=150000&price_reseller_credit=100000&premium_duration_months=12&bank_name=BCA&bank_account=9876543210&bank_holder=DIGITAL PENA" -o /dev/null
paypage="$(curl -s -b "$J_USER" "$BASE/dashboard/billing")"
has "tombol bayar aktif setelah harga diisi admin" "$paypage" "Kirim bukti"
tokp="$(csrf "$paypage")"
curl -s -b "$J_USER" -X POST "$BASE/dashboard/billing/pay" -F "_csrf=$tokp" \
  -F "invitation_id=$PID" -F "amount=150000" -F "note=Transfer BCA a.n. Uji" \
  -F "proof=@$TMP/bukti.png" -o /dev/null
bill="$(curl -s -b "$J_USER" "$BASE/dashboard/billing")"
has "pembayaran tercatat pending" "$bill" "pending"

echo "== 7. Admin =="
curl -s -c "$J_ADMIN" -X POST "$BASE/login" -d "email=admin@undangankita.local&password=$ADMIN_PASS" -o /dev/null
adm="$(curl -s -b "$J_ADMIN" "$BASE/admin")"
has "admin masuk ke ringkasan" "$adm" "Ringkasan"
check "user biasa dilarang buka admin" "$(code -b "$J_USER" "$BASE/admin")" 403
pays="$(curl -s -b "$J_ADMIN" "$BASE/admin/payments?status=pending")"
has "antrean verifikasi memuat bukti" "$pays" "bukti transfer"
atok="$(csrf "$pays")"
PAYID="$(python3 -c "
import sqlite3;print(sqlite3.connect('$DB').execute(\"select max(id) from payments where status='pending'\").fetchone()[0])")"
curl -s -b "$J_ADMIN" -X POST "$BASE/admin/payments/$PAYID/review" -d "_csrf=$atok&decision=approve&note=Transfer dicek di mutasi BCA" -o /dev/null
check "undangan premium aktif setelah disetujui" "$(code "$BASE/u/$PSLUG")" 200
pub3="$(curl -s "$BASE/u/$PSLUG")"
check "flag premium tersimpan setelah verifikasi" "$(python3 -c "
import sqlite3;print(sqlite3.connect('$DB').execute('select premium_unlocked from invitations where id=$PID').fetchone()[0])")" 1
hasnt "watermark hilang di premium" "$pub3" "Dibuat dengan"
check "masa aktif premium 12 bulan tercatat saat aktivasi" "$(python3 -c "
import sqlite3, datetime
v = sqlite3.connect('$DB').execute('select premium_until from invitations where id=$PID').fetchone()[0]
d = datetime.datetime.strptime(v, '%Y-%m-%dT%H:%M:%SZ').replace(tzinfo=datetime.timezone.utc)
n = datetime.datetime.now(datetime.timezone.utc)
months = (d.year - n.year) * 12 + (d.month - n.month)
print(1 if d > n and 11 <= months <= 12 else 0)")" 1
python3 -c "
import sqlite3
c = sqlite3.connect('$DB'); c.execute(\"update invitations set premium_until='2020-01-01T00:00:00Z' where id=$PID\"); c.commit()"
check "premium kedaluwarsa terkunci lagi (402)" "$(code "$BASE/u/$PSLUG")" 402
preview_exp="$(curl -s -b "$J_USER" "$BASE/u/$PSLUG")"
has "watermark kembali setelah masa aktif habis" "$preview_exp" "Dibuat dengan"
python3 -c "
import sqlite3, datetime
c = sqlite3.connect('$DB'); c.execute(\"update invitations set premium_until=? where id=$PID\", ((datetime.datetime.now(datetime.timezone.utc) + datetime.timedelta(days=365)).strftime('%Y-%m-%dT%H:%M:%SZ'),)); c.commit()"
check "premium aktif lagi setelah masa aktif diperpanjang" "$(code "$BASE/u/$PSLUG")" 200
check "approve kedua kali ditolak" "$(curl -s -b "$J_ADMIN" -X POST "$BASE/admin/payments/$PAYID/review" -d "_csrf=$atok&decision=approve" -o /dev/null -w '%{http_code}')" 303
for p in users invitations templates settings resellers; do
  check "admin /$p" "$(code -b "$J_ADMIN" "$BASE/admin/$p")" 200
done

echo "== 8. Harga & setting =="
sp="$(curl -s -b "$J_ADMIN" "$BASE/admin/settings")"
stok="$(csrf "$sp")"
curl -s -b "$J_ADMIN" -X POST "$BASE/admin/settings" -d "_csrf=$stok&price_premium=150000&price_reseller_credit=100000&bank_name=BCA&bank_account=9876543210&bank_holder=DIGITAL PENA&brand_name=UndanganKita&site_tagline=Undangan digital rapi." -o /dev/null
land="$(curl -s "$BASE/")"
has "harga premium tampil setelah diatur admin" "$land" "150.000"
check "harga bukan angka ditolak" "$(curl -s -b "$J_ADMIN" -X POST "$BASE/admin/settings" -d "_csrf=$stok&price_premium=seratus" -o /dev/null -w '%{http_code}')" 303
curl -s -b "$J_ADMIN" -X POST "$BASE/admin/settings" -d "_csrf=$stok&premium_duration_months=6" -o /dev/null
paypage6="$(curl -s -b "$J_USER" "$BASE/dashboard/billing")"
has "ubah masa aktif di setting langsung berlaku" "$paypage6" "6 bulan"
curl -s -b "$J_ADMIN" -X POST "$BASE/admin/settings" -d "_csrf=$stok&premium_duration_months=12" -o /dev/null

echo "== 8b. Paket akun (model jual kedua) =="
planspage="$(curl -s -b "$J_ADMIN" "$BASE/admin/plans")"
has "halaman admin paket akun terbuka" "$planspage" "Paket akun"
ptok="$(csrf "$planspage")"
curl -s -b "$J_ADMIN" -X POST "$BASE/admin/plans/new" \
  -d "_csrf=$ptok&name=Paket Tanpa Harga&price=&duration_days=30&quota_invitations=2&sort=10" -o /dev/null
PLAN0="$(python3 -c "
import sqlite3;print(sqlite3.connect('$DB').execute('select max(id) from plans').fetchone()[0])")"
billpage="$(curl -s -b "$J_USER" "$BASE/dashboard/billing")"
btok="$(csrf "$billpage")"
has "paket akun tampil di tagihan user" "$billpage" "Paket Tanpa Harga"
has "paket tanpa harga tampil 'belum diatur'" "$billpage" "belum diatur"
BEFORE_N="$(python3 -c "
import sqlite3;print(sqlite3.connect('$DB').execute(\"select count(*) from payments where kind='plan'\").fetchone()[0])")"
curl -s -b "$J_USER" -X POST "$BASE/dashboard/billing/plan" -F "_csrf=$btok" -F "plan_id=$PLAN0" \
  -F "proof=@$TMP/bukti.png" -o /dev/null
AFTER_N="$(python3 -c "
import sqlite3;print(sqlite3.connect('$DB').execute(\"select count(*) from payments where kind='plan'\").fetchone()[0])")"
check "paket tanpa harga tidak bisa dibeli" "$AFTER_N" "$BEFORE_N"

ptok="$(csrf "$(curl -s -b "$J_ADMIN" "$BASE/admin/plans")")"
curl -s -b "$J_ADMIN" -X POST "$BASE/admin/plans/new" \
  -d "_csrf=$ptok&name=Paket Uji Dua&price=99000&duration_days=30&quota_invitations=2&sort=20" -o /dev/null
PLAN1="$(python3 -c "
import sqlite3;print(sqlite3.connect('$DB').execute(\"select id from plans where name='Paket Uji Dua'\").fetchone()[0])")"
billpage="$(curl -s -b "$J_USER" "$BASE/dashboard/billing")"
has "harga paket dari setting tampil" "$billpage" "99.000"
btok="$(csrf "$billpage")"
curl -s -b "$J_USER" -X POST "$BASE/dashboard/billing/plan" -F "_csrf=$btok" -F "plan_id=$PLAN1" \
  -F "amount=1000" -F "note=transfer paket" -F "proof=@$TMP/bukti.png" -o /dev/null
read -r PPAY PAMT <<<"$(python3 -c "
import sqlite3;c=sqlite3.connect('$DB');r=c.execute(\"select id,amount from payments where kind='plan' order by id desc\").fetchone();print(r[0],r[1])")"
check "nominal paket diambil dari setting, bukan form" "$PAMT" 99000
curl -s -b "$J_ADMIN" -X POST "$BASE/admin/payments/$PPAY/review" -d "_csrf=$atok&decision=approve" -o /dev/null
read -r QT QU <<<"$(python3 -c "
import sqlite3;c=sqlite3.connect('$DB');r=c.execute('select quota_total,quota_used from subscriptions where payment_id=$PPAY').fetchone();print(r[0],r[1])")"
check "verifikasi admin memberi kuota 2" "$QT" 2
check "kuota awal belum terpakai" "$QU" 0

newpage="$(curl -s -b "$J_USER" "$BASE/dashboard/new")"; tok="$(csrf "$newpage")"
PLOC="$(curl -s -b "$J_USER" -X POST "$BASE/dashboard/new" \
  -d "title=Premium Paket Satu $STAMP&template_code=premium-rose&_csrf=$tok" -D - -o /dev/null \
  | grep -i '^location:' | tr -d '\r')"
PK1="$(printf '%s' "$PLOC" | grep -o '/dashboard/i/[0-9]*' | grep -o '[0-9]*$')"
read -r UN1 QU1 <<<"$(python3 -c "
import sqlite3;c=sqlite3.connect('$DB');r=c.execute('select premium_unlocked from invitations where id=$PK1').fetchone();q=c.execute('select quota_used from subscriptions where payment_id=$PPAY').fetchone();print(r[0],q[0])")"
check "undangan premium aktif pakai kuota" "$UN1" 1
check "kuota terpotong 1" "$QU1" 1
PK1SLUG="$(python3 -c "
import sqlite3;print(sqlite3.connect('$DB').execute('select slug from invitations where id=$PK1').fetchone()[0])")"
check "undangan premium (paket) langsung bisa dibuka" "$(code "$BASE/u/$PK1SLUG")" 200

curl -s -b "$J_USER" -X POST "$BASE/dashboard/new" \
  -d "title=Premium Paket Dua $STAMP&template_code=premium-rose&_csrf=$tok" -o /dev/null
curl -s -b "$J_USER" -X POST "$BASE/dashboard/new" \
  -d "title=Premium Paket Tiga $STAMP&template_code=premium-rose&_csrf=$tok" -o /dev/null
PK3="$(python3 -c "
import sqlite3;print(sqlite3.connect('$DB').execute(\"select max(id) from invitations where title like 'Premium Paket Tiga%'\").fetchone()[0])")"
PK3SLUG="$(python3 -c "
import sqlite3;print(sqlite3.connect('$DB').execute('select slug from invitations where id=$PK3').fetchone()[0])")"
check "kuota habis -> undangan premium terkunci lagi (402)" "$(code "$BASE/u/$PK3SLUG")" 402
curl -s -b "$J_USER" -X POST "$BASE/dashboard/i/$PK3/use-plan" -d "_csrf=$tok" -o /dev/null
UN3="$(python3 -c "
import sqlite3;print(sqlite3.connect('$DB').execute('select premium_unlocked from invitations where id=$PK3').fetchone()[0])")"
check "pakai kuota saat habis ditolak (tetap terkunci)" "$UN3" 0
python3 -c "
import sqlite3;c=sqlite3.connect('$DB');c.execute(\"update subscriptions set expires_at='2020-01-01T00:00:00Z' where payment_id=$PPAY\");c.commit()"
curl -s -b "$J_USER" -X POST "$BASE/dashboard/i/$PK3/use-plan" -d "_csrf=$tok" -o /dev/null
UN3b="$(python3 -c "
import sqlite3;print(sqlite3.connect('$DB').execute('select premium_unlocked from invitations where id=$PK3').fetchone()[0])")"
check "paket kedaluwarsa tidak bisa dipakai" "$UN3b" 0

echo "== 9. Reseller =="
EMAIL2="reseller$STAMP@contoh.test"
curl -s -c "$J_RES" -X POST "$BASE/register" -d "name=Mitra Uji&email=$EMAIL2&password=$PW" -o /dev/null
UID2="$(python3 -c "
import sqlite3;print(sqlite3.connect('$DB').execute(\"select id from users where email='$EMAIL2'\").fetchone()[0])")"
curl -s -b "$J_ADMIN" -X POST "$BASE/admin/users/$UID2/reseller" -d "_csrf=$atok&brand_name=Undangan Mitra Uji" -o /dev/null
rl="$(curl -s -b "$J_RES" "$BASE/reseller")"
has "dashboard reseller terbuka" "$rl" "Dashboard reseller"
has "brand reseller tampil" "$rl" "Undangan Mitra Uji"
rtok="$(csrf "$rl")"
curl -s -b "$J_RES" -X POST "$BASE/reseller/topup" -F "_csrf=$rtok" -F "amount=1000000" -F "credits=10" -F "note=transfer" -F "proof=@$TMP/bukti.png" -o /dev/null
TOPPAY="$(python3 -c "
import sqlite3;print(sqlite3.connect('$DB').execute(\"select max(id) from payments where kind='reseller_topup'\").fetchone()[0])")"
curl -s -b "$J_ADMIN" -X POST "$BASE/admin/payments/$TOPPAY/review" -d "_csrf=$atok&decision=approve" -o /dev/null
rl="$(curl -s -b "$J_RES" "$BASE/reseller")"
has "saldo kredit masuk 10" "$rl" "<b>10</b>"
rtok="$(csrf "$rl")"
RLOC="$(curl -s -b "$J_RES" -X POST "$BASE/dashboard/new" -d "title=Undangan Klien $STAMP&template_code=premium-rose&_csrf=$rtok" -D - -o /dev/null | grep -i '^location:' | tr -d '\r')"
RNEW="$(printf '%s' "$RLOC" | grep -o '/dashboard/i/[0-9]*' | grep -o '[0-9]*$')"
[ -n "$RNEW" ] && ok "reseller buat undangan premium pakai kredit" || no "reseller buat undangan premium pakai kredit"
bal="$(python3 -c "
import sqlite3;print(sqlite3.connect('$DB').execute(\"select credit_balance from resellers where user_id=$UID2\").fetchone()[0])")"
check "kredit terpotong sesuai harga (10->9)" "$bal" 9
RSLUG="$(python3 -c "
import sqlite3;print(sqlite3.connect('$DB').execute('select slug from invitations where id=$RNEW').fetchone()[0])")"
rpub="$(curl -s "$BASE/u/$RSLUG")"
has "undangan reseller tampil dengan brand reseller" "$rpub" "Undangan Mitra Uji"
hasnt "brand platform tidak muncul di undangan reseller" "$rpub" "Dibuat dengan"

echo "== 10. Isolasi data & keamanan =="
check "user lain tidak bisa buka editor" "$(code -b "$J_RES" "$BASE/dashboard/i/$INV")" 403
check "user lain tidak bisa simpan data" "$(code -b "$J_RES" -X POST "$BASE/dashboard/i/$INV/save" -d "_csrf=$rtok&name_a=Maling")" 403
check "path traversal /media" "$(code "$BASE/media/../../../etc/passwd")" 404
check "path traversal /static" "$(code "$BASE/static/../app.py")" 404
xss_name="<script>alert(1)</script>"
curl -s -b "$J_USER" -X POST "$BASE/dashboard/i/$INV/save" --data-urlencode "_csrf=$tok" --data-urlencode "name_a=$xss_name" -o /dev/null
pub4="$(curl -s "$BASE/u/$SLUG")"
hasnt "XSS di nama di-escape" "$pub4" "<script>alert(1)</script>"
has "teks ter-escape tampil aman" "$pub4" "&lt;script&gt;"
check "hapus undangan orang lain ditolak" "$(code -b "$J_RES" -X POST "$BASE/dashboard/i/$INV/delete" -d "_csrf=$rtok")" 403
check "media file tak dikenal 404" "$(code "$BASE/media/0000000000000000.jpg")" 404
check "logout" "$(code -b "$J_USER" -X POST "$BASE/logout" -d "_csrf=$tok")" 303
check "dashboard setelah logout" "$(code -b "$J_USER" "$BASE/dashboard")" 401

echo "== 11. Ganti brand cukup lewat setting (tanpa ubah kode) =="
BRAND_LAMA="$(python3 -c "
import sqlite3;print(sqlite3.connect('$DB').execute(\"select value from settings where key='brand_name'\").fetchone()[0])")"
sp="$(curl -s -b "$J_ADMIN" "$BASE/admin/settings")"; stok="$(csrf "$sp")"
curl -s -b "$J_ADMIN" -X POST "$BASE/admin/settings" \
  -d "_csrf=$stok&brand_name=UndanganUjiBaru&site_tagline=Tagline uji." -o /dev/null
land2="$(curl -s "$BASE/")"
has "nama brand baru muncul di landing" "$land2" "UndanganUjiBaru"
has "tagline baru muncul di landing" "$land2" "Tagline uji."
hasnt "nama brand lama hilang dari landing" "$land2" "UndanganKita"
pub5="$(curl -s "$BASE/u/$SLUG")"
has "watermark undangan pakai brand baru" "$pub5" "Dibuat dengan UndanganUjiBaru"
curl -s -b "$J_ADMIN" -X POST "$BASE/admin/settings" \
  -d "_csrf=$stok&brand_name=$BRAND_LAMA&site_tagline=Undangan digital rapi, siap sebar dalam hitungan menit." -o /dev/null
land3="$(curl -s "$BASE/")"
has "brand bisa dikembalikan lewat setting" "$land3" "$BRAND_LAMA"

echo "== 12. Slot template dipasang tanpa ubah kode inti =="
SLOT="$DIR/templates/uji-slot"
mkdir -p "$SLOT"
cat > "$SLOT/meta.json" <<'JSON'
{"name": "Uji Slot", "category": "pernikahan", "is_premium": false, "sort": 5}
JSON
cat > "$SLOT/layout.html" <<'HTML'
<!doctype html><html lang="id"><head><meta charset="utf-8">
<title>{{PAGE_TITLE}}</title><style>:root{ {{THEME_CSS}} }</style></head>
<body><p>SLOT-UJI-TERPAKAI</p>{{COVER_HTML}}{{RSVP_HTML}}{{WATERMARK_HTML}}</body></html>
HTML
curl -s -b "$J_ADMIN" -X POST "$BASE/admin/templates/sync" -d "_csrf=$atok&" -o /dev/null
tplpage="$(curl -s -b "$J_ADMIN" "$BASE/admin/templates")"
has "template baru terdeteksi otomatis dari folder" "$tplpage" "uji-slot"
curl -s -c "$J_USER" -X POST "$BASE/login" -d "email=$EMAIL&password=$PW" -o /dev/null
newpage="$(curl -s -b "$J_USER" "$BASE/dashboard/new")"; tok="$(csrf "$newpage")"
has "template baru muncul di pilihan user" "$newpage" "Uji Slot"
uloc="$(curl -s -b "$J_USER" -X POST "$BASE/dashboard/new" \
  -d "title=Undangan Slot $STAMP&template_code=uji-slot&_csrf=$tok" -D - -o /dev/null \
  | grep -i '^location:' | tr -d '\r')"
UIDINV="$(printf '%s' "$uloc" | grep -o '/dashboard/i/[0-9]*' | grep -o '[0-9]*$')"
curl -s -b "$J_USER" -X POST "$BASE/dashboard/i/$UIDINV/activate" -d "_csrf=$tok&" -o /dev/null
USLUG="$(python3 -c "
import sqlite3;print(sqlite3.connect('$DB').execute('select slug from invitations where id=$UIDINV').fetchone()[0])")"
slotpub="$(curl -s "$BASE/u/$USLUG")"
has "layout.html dari folder template dipakai" "$slotpub" "SLOT-UJI-TERPAKAI"
has "fragmen standar tetap jalan di layout baru" "$slotpub" "Dibuat dengan"
rm -rf "$SLOT"
curl -s -b "$J_ADMIN" -X POST "$BASE/admin/templates/sync" -d "_csrf=$atok&" -o /dev/null
slotpub2="$(curl -s "$BASE/u/$USLUG")"
hasnt "folder template dihapus -> balik ke layout dasar" "$slotpub2" "SLOT-UJI-TERPAKAI"
has "halaman tetap jalan setelah folder dihapus" "$slotpub2" "Dibuat dengan"

echo "== 13. Tanpa domain: link relatif; site_url bikin absolut =="
dash0="$(curl -s -b "$J_USER" "$BASE/dashboard")"
has "tanpa site_url, tombol salin pakai path relatif" "$dash0" "data-copy=\"/u/$SLUG\""
pub0="$(curl -s "$BASE/u/$SLUG")"
hasnt "tanpa site_url tidak ada og:url (belum ada domain)" "$pub0" "og:url"
sp2="$(curl -s -b "$J_ADMIN" "$BASE/admin/settings")"; stok2="$(csrf "$sp2")"
loc="$(curl -s -b "$J_ADMIN" -X POST "$BASE/admin/settings" -d "_csrf=$stok2&site_url=bukandomain" -o /dev/null -w '%{redirect_url}')"
has "site_url tanpa http/https ditolak" "$(curl -s -b "$J_ADMIN" "$loc")" "URL situs harus diawali"
has "site_url ngawur tidak tersimpan" "$(curl -s -b "$J_USER" "$BASE/dashboard")" "data-copy=\"/u/$SLUG\""
curl -s -b "$J_ADMIN" -X POST "$BASE/admin/settings" -d "_csrf=$stok2&site_url=$BASE" -o /dev/null
has "site_url diisi -> link salin jadi absolut" "$(curl -s -b "$J_USER" "$BASE/dashboard")" "data-copy=\"$BASE/u/$SLUG\""
has "site_url diisi -> og:url absolut di halaman tamu" "$(curl -s "$BASE/u/$SLUG")" "property=\"og:url\" content=\"$BASE/u/$SLUG\""
curl -s -b "$J_ADMIN" -X POST "$BASE/admin/settings" -d "_csrf=$stok2&site_url=" -o /dev/null
has "site_url dikosongkan -> link balik relatif" "$(curl -s -b "$J_USER" "$BASE/dashboard")" "data-copy=\"/u/$SLUG\""

echo "== 14. Cookie sesi: Secure hanya kalau lewat HTTPS (proxy/tunnel) =="
AEMAIL="${UKITA_ADMIN_EMAIL:-admin@undangankita.local}"
# Urutan atribut: ... SameSite=Lax; Max-Age=259200[; Secure]
sc(){ curl -s -D - -o /dev/null -X POST "$BASE/login" "$@" \
  -d "email=$AEMAIL&password=$ADMIN_PASS&_csrf=" | grep -i '^set-cookie' | grep -ci 'secure'; }
check "login via X-Forwarded-Proto https -> cookie Secure" "$(sc -H 'X-Forwarded-Proto: https')" 1
check "login via X-Forwarded-Proto http -> tanpa Secure" "$(sc -H 'X-Forwarded-Proto: http')" 0
check "login tanpa header proxy -> tanpa Secure" "$(sc)" 0

echo
echo "HASIL: $PASS lulus, $FAIL gagal"
rm -rf "$TMP"
[ "$FAIL" -eq 0 ]
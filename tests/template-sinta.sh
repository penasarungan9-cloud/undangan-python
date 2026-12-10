#!/usr/bin/env bash
# Uji nyata: undangan pakai template desain Sinta (bukan template bawaan).
# Cek data user benar-benar mengisi halaman, teks contoh Sinta hilang.
set -u
BASE="${1:-http://127.0.0.1:8095}"
DB="${UKITA_DB:?UKITA_DB harus diisi}"
TMP="$(mktemp -d)"
J="$TMP/jar"
STAMP="$(date +%s)$$"
PW="RahasiaKuat123!"
ok=0; no=0
pass(){ ok=$((ok+1)); echo "  PASS  $1"; }
fail(){ no=$((no+1)); echo "  FAIL  $1   ($2)"; }
csrf(){ printf '%s' "$1" | grep -o 'name="_csrf" value="[^"]*"' | head -1 | sed 's/.*value="//;s/"$//'; }
code(){ curl -s -o /dev/null -w '%{http_code}' "$@"; }

EMAIL="sinta$STAMP@contoh.test"
curl -s -c "$J" -b "$J" -X POST "$BASE/register" \
  -d "name=Pemilik Sinta&email=$EMAIL&password=$PW" -o /dev/null -w '' 
D="$(curl -s -b "$J" "$BASE/dashboard")"
case "$D" in *"Undangan Saya"*) pass "daftar + dashboard";; *) fail "daftar + dashboard" "dashboard tidak tampil";; esac

NEW="$(curl -s -b "$J" "$BASE/dashboard/new")"
TOK="$(csrf "$NEW")"
case "$NEW" in *"g01-bersih-sage"*) pass "template Sinta muncul di pilihan user";; *) fail "template Sinta muncul di pilihan user" "kode template tidak ada";; esac
case "$NEW" in *"Bersih Sage"*) pass "nama template Sinta tampil";; *) fail "nama template Sinta tampil" "-";; esac

LOC="$(curl -s -b "$J" -X POST "$BASE/dashboard/new" \
  -d "title=Undangan Sinta $STAMP&template_code=g01-bersih-sage&_csrf=$TOK" -D - -o /dev/null \
  | grep -i '^location:' | tr -d '\r' | sed 's/.*\/dashboard\/i\///;s/[^0-9].*//')"
[ -n "$LOC" ] && pass "undangan dibuat dengan template Sinta (id=$LOC)" || { fail "undangan dibuat dengan template Sinta" "tidak dapat id"; exit 1; }

SLUG="$(python3 -c "
import sqlite3;print(sqlite3.connect('$DB').execute('select slug from invitations where id=$LOC').fetchone()[0])")"

ED="$(curl -s -b "$J" "$BASE/dashboard/i/$LOC")"
TOK2="$(csrf "$ED")"
curl -s -b "$J" -X POST "$BASE/dashboard/i/$LOC/save" -o /dev/null \
  -d "_csrf=$TOK2" \
  -d "name_a=Rangga" -d "name_a_full=Rangga Wijaya Kusuma" -d "name_a_parents=Bapak Hendra dan Ibu Sri" \
  -d "name_b=Sekar" -d "name_b_full=Sekar Ayu Pramesti" -d "name_b_parents=Bapak Joko dan Ibu Ratna" \
  -d "event_dt_raw=2027-03-20 09:00" -d "event_place=Balai Kartini Jakarta" -d "event_time=09.00 WIB" \
  -d "maps_query=Balai Kartini Jakarta" -d "akad_dt_raw=2027-03-20 07:00" -d "akad_place=Masjid Al-Azhar" \
  -d "akad_time=07.00 WIB" -d "akad_label=Akad Nikah" -d "event_label=Resepsi" \
  -d "intro=Dengan memohon rahmat Allah kami mengundang Bapak/Ibu." \
  -d "quote_source=QS. Ar-Rum: 21" \
  -d "bank_0_name=BCA" -d "bank_0_number=1234567890" -d "bank_0_holder=Rangga Wijaya"

P="$(curl -s "$BASE/u/$SLUG")"
case "$P" in *"Rangga Wijaya Kusuma"*) pass "nama lengkap mempelai terisi";; *) fail "nama lengkap mempelai terisi" "tidak ada";; esac
case "$P" in *"Sekar Ayu Pramesti"*) pass "nama mempelai kedua terisi";; *) fail "nama mempelai kedua terisi" "tidak ada";; esac
case "$P" in *"Rangga"*"Sekar"*) pass "nama panggilan terisi";; *) fail "nama panggilan terisi" "-";; esac
case "$P" in *"Balai Kartini Jakarta"*) pass "lokasi acara terisi";; *) fail "lokasi acara terisi" "-";; esac
case "$P" in *"Joko"*) pass "nama orang tua terisi";; *) fail "nama orang tua terisi" "-";; esac
case "$P" in *"1234567890"*"Rangga Wijaya"*) pass "rekening amplop terisi";; *) fail "rekening amplop terisi" "-";; esac
case "$P" in *"(contoh)"*) fail "teks contoh Sinta hilang" "masih ada '(contoh)'";; *) pass "teks contoh Sinta hilang";; esac
case "$P" in *"Raka Pratama"*|*"Nadia Ayu"*) fail "nama contoh Sinta tidak bocor" "nama contoh masih tampil";; *) pass "nama contoh Sinta tidak bocor";; esac
case "$P" in *"Bersih Sage"*) fail "nama template tidak bocor ke halaman tamu" "nama tampilan muncul";; *) pass "nama template tidak bocor ke halaman tamu";; esac
case "$P" in *"data-field="*) pass "atribut data-field tetap dipakai renderer (normal)";; *) pass "atribut data-field tidak wajib";; esac
case "$P" in *"/static/invite/base.css"*) pass "CSS bersama terpasang";; *) fail "CSS bersama terpasang" "link base.css tidak ada";; esac
case "$P" in *"/static/invite/g01-bersih-sage.css"*) pass "CSS template terpasang";; *) fail "CSS template terpasang" "link style template tidak ada";; esac
case "$P" in *"preview-flag"*) fail "penanda preview Sinta dibuang" "preview-flag masih ada";; *) pass "penanda preview Sinta dibuang";; esac
case "$P" in *"countdown"*) pass "blok countdown ada";; *) fail "blok countdown ada" "-";; esac
case "$P" in *"rsvp"*) pass "form RSVP ada";; *) fail "form RSVP ada" "-";; esac

# template premium Sinta ikut terkunci sampai dibayar
NEW2="$(curl -s -b "$J" "$BASE/dashboard/new")"
TOK4="$(csrf "$NEW2")"
curl -s -b "$J" -X POST "$BASE/dashboard/new" -o /dev/null \
  -d "title=Premium Sinta $STAMP&template_code=p01-editorial-tegas&_csrf=$TOK4"
PSLUG="$(python3 -c "
import sqlite3;c=sqlite3.connect('$DB')
r=c.execute(\"select slug from invitations where template_code='p01-editorial-tegas' order by id desc limit 1\").fetchone()
print(r[0] if r else '')")"
if [ -n "$PSLUG" ]; then
  C="$(code "$BASE/u/$PSLUG")"
  [ "$C" = "402" ] && pass "template premium Sinta terkunci (402)" || fail "template premium Sinta terkunci (402)" "dapat=$C"
else
  fail "template premium Sinta terkunci (402)" "undangan premium tidak terbentuk"
fi
case "$P" in *"ws-g01"*|*"data-tpl"*) fail "ID template unik di halaman" "sisa penanda";; *) pass "halaman template Sinta bersih dari sisa penanda";; esac

echo ""
echo "HASIL: $ok lulus, $no gagal"
rm -rf "$TMP"
[ "$no" -eq 0 ] || exit 1
exit 0
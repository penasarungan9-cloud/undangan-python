"""Inti aplikasi: parsing request (form/multipart), sesi, CSRF, upload, render.

Tanpa framework: hanya stdlib. PIL dipakai kalau tersedia (kompres foto),
kalau tidak ada, file disimpan apa adanya.
"""
import hashlib
import hmac
import html
import io
import json
import os
import re
import secrets
import shutil
import unicodedata
from datetime import datetime, timedelta, timezone

from . import brand, db

BASE = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
UPLOAD_DIR = os.path.join(BASE, "uploads")
STATIC_DIR = os.path.join(BASE, "static")
TEMPLATE_DIR = os.path.join(BASE, "templates")


def asset_url(name):
    """URL aset statis + versi (mtime+ukuran) supaya browser tidak memakai file lama."""
    try:
        st = os.stat(os.path.join(STATIC_DIR, name))
        ver = f"{int(st.st_mtime):x}{st.st_size:x}"
    except OSError:
        ver = "0"
    return f"/static/{name}?v={ver}"

MAX_BODY = 32 * 1024 * 1024          # batas total body request
HARD_MAX_FILE = 20 * 1024 * 1024     # batas per file
IMG_MAX = 8 * 1024 * 1024
AUDIO_MAX = 15 * 1024 * 1024
SESSION_HOURS = 72

IMAGE_EXT = {"jpg", "jpeg", "png", "webp", "gif"}
AUDIO_EXT = {"mp3", "m4a", "ogg", "wav"}
PROOF_EXT = {"jpg", "jpeg", "png", "webp", "pdf"}

try:  # opsional: kompresi foto
    from PIL import Image  # type: ignore
except Exception:  # pragma: no cover
    Image = None


# --------------------------------------------------------------------------
# util kecil
# --------------------------------------------------------------------------
def esc(v):
    return html.escape("" if v is None else str(v), quote=True)


def now():
    return db.now()


def parse_dt(value):
    """Terima 'YYYY-MM-DDTHH:MM' dari <input type=datetime-local>."""
    if not value:
        return None
    for fmt in ("%Y-%m-%dT%H:%M", "%Y-%m-%d %H:%M", "%Y-%m-%dT%H:%M:%S"):
        try:
            return datetime.strptime(value.strip(), fmt).replace(tzinfo=timezone.utc)
        except ValueError:
            continue
    return None


def fmt_dt(value, fmt="%d %B %Y, %H:%M"):
    dt = parse_dt(value) if isinstance(value, str) else value
    return dt.strftime(fmt) + " UTC" if dt else ""


BULAN = ["Januari", "Februari", "Maret", "April", "Mei", "Juni", "Juli",
         "Agustus", "September", "Oktober", "November", "Desember"]


def fmt_tanggal_id(value):
    dt = parse_dt(value) if isinstance(value, str) else value
    if not dt:
        return "tanggal menyusul"
    return f"{dt.day} {BULAN[dt.month - 1]} {dt.year}"


def to_int(value, default=0, lo=None, hi=None):
    try:
        out = int(str(value).strip())
    except (TypeError, ValueError):
        out = default
    if lo is not None:
        out = max(lo, out)
    if hi is not None:
        out = min(hi, out)
    return out


def slugify(text):
    text = unicodedata.normalize("NFKD", text or "").encode("ascii", "ignore").decode()
    text = re.sub(r"[^a-zA-Z0-9]+", "-", text).strip("-").lower()
    return text[:60] or "undangan"


def unique_slug(conn, base):
    base = slugify(base)
    slug, n = base, 1
    while conn.execute("SELECT 1 FROM invitations WHERE slug=?", (slug,)).fetchone():
        n += 1
        slug = f"{base}-{n}"
    return slug


SLUG_RE = re.compile(r"^[a-z0-9][a-z0-9-]{1,62}$")
MEDIA_RE = re.compile(r"^[a-f0-9]{16}\.(jpg|jpeg|png|webp|gif|mp3|m4a|ogg|wav|pdf)$")
RE_HEX = re.compile(r"^#[0-9a-fA-F]{6}$")


def youtube_id(url):
    url = (url or "").strip()
    if not url:
        return ""
    pats = [
        r"(?:youtube\.com/watch\?(?:.*&)?v=)([A-Za-z0-9_-]{6,20})",
        r"(?:youtu\.be/)([A-Za-z0-9_-]{6,20})",
        r"(?:youtube\.com/embed/)([A-Za-z0-9_-]{6,20})",
        r"(?:youtube\.com/shorts/)([A-Za-z0-9_-]{6,20})",
    ]
    for p in pats:
        m = re.search(p, url)
        if m:
            return m.group(1)
    return ""


def site_base(settings):
    """Base URL absolut dari setting `site_url` (kosong = domain belum dipilih).

    Aplikasi v1 sengaja tidak punya domain, jadi semua link tetap path relatif
    sampai admin mengisi setting ini. Tidak ada domain yang ditanam di kode.
    """
    raw = ((settings or {}).get("site_url") or "").strip().rstrip("/")
    return raw if re.match(r"^https?://[^\s/]+$", raw) else ""


def abs_url(path, settings):
    """Path aplikasi -> URL absolut kalau `site_url` sudah diisi, kalau belum tetap path."""
    if not path.startswith("/"):
        path = "/" + path
    base = site_base(settings)
    return f"{base}{path}" if base else path


def rupiah(n):
    try:
        n = int(n)
    except (TypeError, ValueError):
        return "-"
    return "Rp " + f"{n:,}".replace(",", ".")


# --------------------------------------------------------------------------
# masa aktif premium (setting premium_duration_months, default 12 bulan)
# --------------------------------------------------------------------------
PREMIUM_MONTHS_DEFAULT = 12


def premium_months(settings):
    """Bulan masa aktif premium dari setting admin. Kosong/ngawur -> 12 bulan."""
    raw = ((settings or {}).get("premium_duration_months") or "").strip()
    try:
        n = int(raw)
    except ValueError:
        return PREMIUM_MONTHS_DEFAULT
    return n if 1 <= n <= 120 else PREMIUM_MONTHS_DEFAULT


def add_months(dt, months):
    """Tambah bulan kalender (31 Jan + 1 bulan = 28/29 Feb), aman untuk akhir bulan."""
    y, m = divmod(dt.month - 1 + months, 12)
    year, month = dt.year + y, m + 1
    # hari disesuaikan kalau bulan tujuan lebih pendek
    for day in (dt.day, 30, 29, 28):
        try:
            return dt.replace(year=year, month=month, day=day)
        except ValueError:
            continue
    return dt.replace(year=year, month=month, day=28)


def premium_until_iso(settings, start=None):
    """Batas masa aktif premium untuk aktivasi baru (ISO UTC)."""
    start = start or datetime.now(timezone.utc)
    return add_months(start, premium_months(settings)).strftime("%Y-%m-%dT%H:%M:%SZ")


def premium_active(inv):
    """Premium benar-benar aktif: sudah dibuka DAN belum lewat masa aktif.

    premium_until kosong = data lama sebelum masa aktif diatur, dianggap aktif
    (tidak mematikan undangan yang sudah dibayar).
    """
    try:
        if not inv["premium_unlocked"]:
            return False
        until = (inv["premium_until"] or "").strip()
    except (IndexError, KeyError):
        return bool(inv["premium_unlocked"])
    return not until or until > db.now()


# --------------------------------------------------------------------------
# password & sesi
# --------------------------------------------------------------------------
PBKDF2_ROUNDS = 200_000


def hash_password(password):
    salt = secrets.token_bytes(16)
    dk = hashlib.pbkdf2_hmac("sha256", password.encode(), salt, PBKDF2_ROUNDS)
    return f"pbkdf2_sha256${PBKDF2_ROUNDS}${salt.hex()}${dk.hex()}"


def verify_password(password, stored):
    try:
        algo, rounds, salt_hex, hash_hex = (stored or "").split("$")
        if algo != "pbkdf2_sha256":
            return False
        dk = hashlib.pbkdf2_hmac("sha256", password.encode(),
                                 bytes.fromhex(salt_hex), int(rounds))
        return hmac.compare_digest(dk.hex(), hash_hex)
    except (ValueError, TypeError):
        return False


def _token_hash(token):
    return hashlib.sha256(token.encode()).hexdigest()


def create_session(conn, user_id, ip=""):
    token = secrets.token_urlsafe(32)
    csrf = secrets.token_urlsafe(24)
    exp = (datetime.now(timezone.utc) + timedelta(hours=SESSION_HOURS))
    conn.execute(
        "INSERT INTO sessions(token_hash,user_id,csrf,created_at,expires_at,ip) "
        "VALUES(?,?,?,?,?,?)",
        (_token_hash(token), user_id, csrf, now(),
         exp.strftime("%Y-%m-%dT%H:%M:%SZ"), ip),
    )
    conn.commit()
    return token, csrf


def load_session(conn, token):
    if not token:
        return None
    row = conn.execute(
        "SELECT s.csrf, s.expires_at, u.* FROM sessions s "
        "JOIN users u ON u.id=s.user_id WHERE s.token_hash=?",
        (_token_hash(token),),
    ).fetchone()
    if not row:
        return None
    if row["expires_at"] < now() or not row["is_active"]:
        conn.execute("DELETE FROM sessions WHERE token_hash=?", (_token_hash(token),))
        conn.commit()
        return None
    return row


def destroy_session(conn, token):
    if token:
        conn.execute("DELETE FROM sessions WHERE token_hash=?", (_token_hash(token),))
        conn.commit()


def purge_expired_sessions(conn):
    conn.execute("DELETE FROM sessions WHERE expires_at < ?", (now(),))
    conn.commit()


# --------------------------------------------------------------------------
# upload
# --------------------------------------------------------------------------
MAGIC = {
    "jpg": (b"\xff\xd8\xff",),
    "jpeg": (b"\xff\xd8\xff",),
    "png": (b"\x89PNG\r\n\x1a\n",),
    "gif": (b"GIF87a", b"GIF89a"),
    "webp": (b"RIFF",),
    "mp3": (b"ID3", b"\xff\xfb", b"\xff\xf3", b"\xff\xf2"),
    "m4a": (b"\x00\x00\x00", b"ftyp"),
    "ogg": (b"OggS",),
    "wav": (b"RIFF",),
    "pdf": (b"%PDF",),
}


class UploadError(Exception):
    pass


def compress_image(path, max_side=1600, quality=82):
    """Kecilkan foto kalau PIL tersedia. Gagal -> file dibiarkan apa adanya."""
    if Image is None:
        return False
    try:
        with Image.open(path) as im:
            im = im.convert("RGB") if im.mode not in ("RGB", "L") else im
            im.thumbnail((max_side, max_side), Image.LANCZOS)
            buf = io.BytesIO()
            im.save(buf, format="JPEG", quality=quality, optimize=True)
        if buf.tell() < os.path.getsize(path):
            with open(path, "wb") as f:
                f.write(buf.getvalue())
        return True
    except Exception:
        return False


def save_upload(fileobj, kind="image"):
    """fileobj = (filename, content_bytes). Return nama file tersimpan."""
    filename, content = fileobj
    ext = (filename.rsplit(".", 1)[-1] if "." in filename else "").lower()
    if kind == "image":
        if ext not in IMAGE_EXT:
            raise UploadError("Format gambar harus JPG/PNG/WEBP/GIF.")
        if len(content) > IMG_MAX:
            raise UploadError("Ukuran gambar maksimal 8 MB.")
    elif kind == "audio":
        if ext not in AUDIO_EXT:
            raise UploadError("Format audio harus MP3/M4A/OGG/WAV.")
        if len(content) > AUDIO_MAX:
            raise UploadError("Ukuran audio maksimal 15 MB.")
    elif kind == "proof":
        if ext not in PROOF_EXT:
            raise UploadError("Bukti transfer harus JPG/PNG/WEBP/PDF.")
        if len(content) > IMG_MAX:
            raise UploadError("Ukuran bukti transfer maksimal 8 MB.")
    else:
        raise UploadError("Jenis upload tidak dikenal.")
    if not content:
        raise UploadError("File kosong.")
    magic_ok = any(content.startswith(sig) for sig in MAGIC.get(ext, ()))
    if ext in ("webp",) and content[8:12] != b"WEBP":
        magic_ok = False
    if not magic_ok:
        raise UploadError("Isi file tidak cocok dengan ekstensinya.")
    os.makedirs(UPLOAD_DIR, exist_ok=True)
    name = secrets.token_hex(8) + "." + ("jpg" if ext == "jpeg" else ext)
    path = os.path.join(UPLOAD_DIR, name)
    with open(path, "wb") as f:
        f.write(content)
    if kind == "image" and ext != "gif":
        compress_image(path)
    return name


def delete_upload(name):
    if name and MEDIA_RE.match(name):
        p = os.path.join(UPLOAD_DIR, name)
        try:
            os.remove(p)
        except OSError:
            pass


# --------------------------------------------------------------------------
# multipart parser (stdlib, cukup untuk form HTML biasa)
# --------------------------------------------------------------------------
def parse_multipart(body, content_type):
    m = re.search(r'boundary="?([^\";]+)"?', content_type or "")
    if not m:
        raise UploadError("Boundary multipart tidak ditemukan.")
    boundary = ("--" + m.group(1)).encode()
    fields, files = {}, {}
    for part in body.split(boundary)[1:]:
        if part.startswith(b"--"):
            break
        part = part[2:] if part.startswith(b"\r\n") else part
        head, _, data = part.partition(b"\r\n\r\n")
        if not _:
            continue
        data = data.rstrip(b"\r\n")
        headers = head.decode("utf-8", "replace")
        name_m = re.search(r'name="([^"]*)"', headers)
        if not name_m:
            continue
        field = name_m.group(1)
        fn_m = re.search(r'filename="([^"]*)"', headers)
        if fn_m and fn_m.group(1):
            files.setdefault(field, []).append((os.path.basename(fn_m.group(1)), data))
        else:
            fields[field] = data.decode("utf-8", "replace")
    return fields, files


def first_file(req, field):
    got = req.files.get(field) or []
    return got[0] if got else None


def parse_qs(text):
    from urllib.parse import parse_qs as _p
    return {k: v[0] for k, v in _p(text or "", keep_blank_values=True).items()}


# --------------------------------------------------------------------------
# render template slot
# --------------------------------------------------------------------------
PLACEHOLDER_RE = re.compile(r"\{\{\s*([A-Za-z0-9_]+)\s*\}\}")


def render_text(tpl, mapping):
    def sub(m):
        return str(mapping.get(m.group(1), ""))
    return PLACEHOLDER_RE.sub(sub, tpl)


def read_text(path, default=""):
    try:
        with open(path, encoding="utf-8") as f:
            return f.read()
    except OSError:
        return default


NAV_ICONS = {
    "/admin": '<svg viewBox="0 0 24 24"><rect x="3" y="3" width="7" height="7" rx="1.6"/>'
              '<rect x="14" y="3" width="7" height="7" rx="1.6"/>'
              '<rect x="3" y="14" width="7" height="7" rx="1.6"/>'
              '<rect x="14" y="14" width="7" height="7" rx="1.6"/></svg>',
    "/admin/payments": '<svg viewBox="0 0 24 24"><rect x="2.5" y="5" width="19" height="14" rx="2.5"/>'
                       '<path d="M2.5 10h19"/><path d="M6 15h4"/></svg>',
    "/admin/users": '<svg viewBox="0 0 24 24"><circle cx="9" cy="8" r="3.4"/>'
                    '<path d="M2.8 20c0-3.3 2.8-5.4 6.2-5.4s6.2 2.1 6.2 5.4"/>'
                    '<path d="M16.5 5.2a3.2 3.2 0 0 1 0 6"/><path d="M17.5 14.8c2.2.6 3.7 2.2 3.7 4.4"/></svg>',
    "/admin/invitations": '<svg viewBox="0 0 24 24"><rect x="2.5" y="4.5" width="19" height="15" rx="2.4"/>'
                          '<path d="M3.4 6.2 12 13l8.6-6.8"/></svg>',
    "/admin/templates": '<svg viewBox="0 0 24 24"><rect x="3" y="3.5" width="18" height="17" rx="2.4"/>'
                        '<path d="M3 9h18"/><path d="M9 9v11.5"/></svg>',
    "/admin/plans": '<svg viewBox="0 0 24 24"><path d="M20.5 12.5 12 21l-9-9 8.5-8.5H20a.5.5 0 0 1 .5.5z"/>'
                    '<circle cx="16.2" cy="7.8" r="1.4"/></svg>',
    "/admin/resellers": '<svg viewBox="0 0 24 24"><circle cx="12" cy="5.5" r="2.6"/>'
                        '<circle cx="5.5" cy="18" r="2.6"/><circle cx="18.5" cy="18" r="2.6"/>'
                        '<path d="M12 8.1v4.4M12 12.5 6.5 15.6M12 12.5l5.5 3.1"/></svg>',
    "/admin/settings": '<svg viewBox="0 0 24 24"><circle cx="12" cy="12" r="3.1"/>'
                       '<path d="M19.4 15a1.6 1.6 0 0 0 .3 1.8l.1.1a2 2 0 1 1-2.8 2.8l-.1-.1a1.6 1.6 0 0 0-2.7 1.1v.3a2 2 0 1 1-4 0v-.2a1.6 1.6 0 0 0-2.7-1.1l-.1.1a2 2 0 1 1-2.8-2.8l.1-.1A1.6 1.6 0 0 0 3.7 15a2 2 0 1 1 0-4h.2A1.6 1.6 0 0 0 5 8.3l-.1-.1a2 2 0 1 1 2.8-2.8l.1.1a1.6 1.6 0 0 0 1.8.3H10a1.6 1.6 0 0 0 1-1.5V4a2 2 0 1 1 4 0v.2a1.6 1.6 0 0 0 2.7 1.1l.1-.1a2 2 0 1 1 2.8 2.8l-.1.1a1.6 1.6 0 0 0-.3 1.8V11a1.6 1.6 0 0 0 1.5 1H22a2 2 0 1 1 0 4h-.2a1.6 1.6 0 0 0-1.5 1z"/></svg>',
    "/dashboard": '<svg viewBox="0 0 24 24"><path d="M4 5.5h16v14H4z"/>'
                  '<path d="M4 9.5h16"/><path d="M8 13h7"/><path d="M8 16h4"/></svg>',
    "/dashboard/billing": '<svg viewBox="0 0 24 24"><path d="M6 3.5h12v17l-3-2-3 2-3-2-3 2z"/>'
                          '<path d="M9 8h6"/><path d="M9 12h6"/></svg>',
    "/reseller": '<svg viewBox="0 0 24 24"><path d="M3.5 8.5 12 4l8.5 4.5v7L12 20l-8.5-4.5z"/>'
                 '<path d="M12 11.5V20"/><path d="M3.5 8.5 12 12l8.5-3.5"/></svg>',
    "/password": '<svg viewBox="0 0 24 24"><rect x="4" y="10.5" width="16" height="9.5" rx="2.2"/>'
                 '<path d="M8 10.5V7.8a4 4 0 0 1 8 0v2.7"/></svg>',
}
NAV_ICON_DEFAULT = ('<svg viewBox="0 0 24 24"><circle cx="12" cy="12" r="8"/></svg>')


def _rgb(hex_color):
    h = hex_color.lstrip("#")
    return tuple(int(h[i:i + 2], 16) for i in (0, 2, 4))


def _blend(hex_color, amount, target=(0, 0, 0)):
    """Campur warna hex ke arah target (default hitam) sebesar `amount` 0..1."""
    r, g, b = _rgb(hex_color)
    tr, tg, tb = target
    out = (r * (1 - amount) + tr * amount,
           g * (1 - amount) + tg * amount,
           b * (1 - amount) + tb * amount)
    return "#%02x%02x%02x" % tuple(max(0, min(255, round(c))) for c in out)


def accent_style(color):
    """Variabel aksen dari setting brand (dibuat lebih gelap agar kontras di putih)."""
    if not RE_HEX.match(color or ""):
        return ""
    r, g, b = _rgb(color)
    return ("<style>:root{"
            f"--accent:{color};--accent-ink:{_blend(color, .30)};"
            f"--accent-strong:{_blend(color, .16)};"
            f"--accent-tint:rgba({r},{g},{b},.12)"
            "}</style>")


def _initials(name):
    parts = [p for p in str(name or "").split() if p]
    if not parts:
        return "?"
    if len(parts) == 1:
        return parts[0][:2].upper()
    return (parts[0][0] + parts[-1][0]).upper()


def layout_page(title, body, user=None, nav_extra="", active=""):
    """Kerangka halaman dashboard/admin (bukan halaman undangan tamu).

    Kalau ada user yang login: shell sidebar kiri (fixed 252px, drawer < 900px).
    Kalau tidak: header atas biasa, konten di tengah (landing, login, 404).
    """
    settings = db.get_settings()
    brand_name = brand.name(settings)
    logo = (settings.get("brand_logo") or "").strip()
    color = (settings.get("brand_color") or "").strip()
    brand_visual = (f'<img src="/media/{esc(logo)}" alt="" class="brand-logo">'
                    if MEDIA_RE.match(logo) else "")
    theme = accent_style(color)
    links = []
    if user:
        if user["role"] == "admin":
            links += [("/admin", "Ringkasan"), ("/admin/payments", "Verifikasi"),
                      ("/admin/users", "Pengguna"), ("/admin/invitations", "Undangan"),
                      ("/admin/templates", "Template"), ("/admin/plans", "Paket akun"),
                      ("/admin/resellers", "Reseller"),
                      ("/admin/settings", "Harga & Setting")]
        else:
            links += [("/dashboard", "Undangan Saya"), ("/dashboard/billing", "Tagihan")]
            if user["role"] == "reseller":
                links += [("/reseller", "Reseller")]
        links += [("/password", "Ganti sandi")]
    nav = "".join(
        f'<a href="{esc(h)}" class="{"on" if active == h else ""}"'
        f'{" aria-current=\"page\"" if active == h else ""}>'
        f'{NAV_ICONS.get(h, NAV_ICON_DEFAULT)}<span>{esc(t)}</span></a>'
        for h, t in links
    )
    head = f"""<!doctype html><html lang="id"><head>
<meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>{esc(title)} · {esc(brand_name)}</title>{theme}
<link rel="stylesheet" href="{asset_url("app.css")}"></head>"""
    foot_text = f"© {esc(brand_name)} · v1 internal build, belum dirilis publik."

    if user:
        csrf = esc(user["_csrf"])
        shell = f"""{head}<body class="shell">
<input type="checkbox" id="nav-toggle" class="nav-toggle" aria-label="Buka menu">
<aside class="sidebar" id="sidebar">
  <a class="side-brand" href="/"><span class="dot"></span>{brand_visual}{esc(brand_name)}</a>
  <div class="side-label">Menu</div>
  <nav class="side-nav" aria-label="Menu utama">{nav}</nav>
  <div class="side-foot">
    <span class="avatar" aria-hidden="true">{esc(_initials(user["name"]))}</span>
    <span class="who"><b>{esc(user["name"])}</b><span>{esc(user["role"])}</span></span>
    <form method="post" action="/logout" class="inline">
      <input type="hidden" name="_csrf" value="{csrf}">
      <button class="link" type="submit">Keluar</button></form>
  </div>
</aside>
<div class="shell-main">
  <header class="topbar">
    <label class="hamburger" for="nav-toggle" title="Menu" aria-label="Menu"><i></i><i></i><i></i></label>
    <span class="topbar-brand">{esc(brand_name)}</span>
    <span class="topbar-user">{esc(user["name"])}</span>
  </header>
  <main><div class="content">{body}</div></main>
  <footer class="foot"><div class="wrap">{foot_text}</div></footer>
</div>
<label class="scrim" for="nav-toggle" aria-label="Tutup menu"></label>
</body></html>"""
        return shell

    return f"""{head}<body class="plain">
<header class="top"><div class="wrap">
<a class="brand" href="/">{brand_visual}{esc(brand_name)}</a>
<nav class="nav">{nav}</nav></div></header>
<main class="wrap">{body}</main>
<footer class="foot"><div class="wrap">{foot_text}</div></footer>
</body></html>"""


def flash_from_query(q):
    out = []
    if q.get("ok"):
        out.append(f'<div class="alert ok">{esc(q["ok"])}</div>')
    if q.get("err"):
        out.append(f'<div class="alert err">{esc(q["err"])}</div>')
    return "".join(out)


# --------------------------------------------------------------------------
# token publik (RSVP) + pembatas percobaan
# --------------------------------------------------------------------------
def site_secret(conn):
    row = conn.execute("SELECT value FROM settings WHERE key='site_secret'").fetchone()
    if row and row["value"]:
        return row["value"]
    val = secrets.token_hex(32)
    conn.execute("INSERT INTO settings(key,value) VALUES('site_secret',?) "
                 "ON CONFLICT(key) DO UPDATE SET value=excluded.value", (val,))
    conn.commit()
    return val


def rsvp_token(conn, slug):
    return hmac.new(site_secret(conn).encode(), f"rsvp:{slug}".encode(),
                    hashlib.sha256).hexdigest()[:40]


def check_rsvp_token(conn, slug, token):
    return hmac.compare_digest(rsvp_token(conn, slug), str(token or ""))


_ATTEMPTS = {}


def rate_limit(key, limit, window_sec):
    """True kalau masih boleh (dan hitungan ditambah)."""
    import time
    now_ts = time.time()
    bucket = _ATTEMPTS.setdefault(key, [])
    bucket[:] = [t for t in bucket if now_ts - t < window_sec]
    if len(bucket) >= limit:
        return False
    bucket.append(now_ts)
    return True


def reset_rate(key):
    _ATTEMPTS.pop(key, None)
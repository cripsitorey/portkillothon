#!/usr/bin/env python3
"""Panel web local para administrar los fondos de pantalla.

Abre http://127.0.0.1:8737  (Mod+Shift+W en niri)

Solo escucha en 127.0.0.1. Las acciones que modifican archivos exigen un header
propio y un Origin local, así ninguna otra página abierta en el navegador puede
usarlas (CSRF / DNS rebinding). Borrar manda a la papelera, nunca elimina.
"""

import hashlib
import json
import mimetypes
import os
import re
import shutil
import subprocess
import threading
import urllib.parse
from http import HTTPStatus
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

HOST = "127.0.0.1"
PORT = int(os.environ.get("WALLPANEL_PORT", "8737"))
HOME = Path.home()
WALL_DIR = Path(os.environ.get("WALLPANEL_DIR", HOME / "Pictures/Wallpapers")).resolve()
WALLPAPER_SH = HOME / ".config/scripts/wallpaper.sh"
STATE = HOME / ".cache/wallpaper/current"
THUMBS = HOME / ".cache/wallpaper/panel-thumbs"
WALLUST = HOME / ".cache/wallust/colors.json"
STATIC = Path(__file__).resolve().parent

IMAGE_EXT = {".jpg", ".jpeg", ".png", ".webp", ".bmp", ".tiff", ".avif"}
GIF_EXT = {".gif"}
VIDEO_EXT = {".mp4", ".webm", ".mkv", ".mov", ".m4v", ".avi"}
ALL_EXT = IMAGE_EXT | GIF_EXT | VIDEO_EXT
VARIANTS = ("Dark", "Light")
THEME_RE = re.compile(r"^[\w][\w .+-]{0,47}$")
MAX_UPLOAD = 4 * 1024**3  # 4 GB
CHUNK = 1024 * 1024
ALLOWED_HOSTS = {f"127.0.0.1:{PORT}", f"localhost:{PORT}"}
ALLOWED_ORIGINS = {f"http://{h}" for h in ALLOWED_HOSTS}

mimetypes.add_type("video/x-matroska", ".mkv")
mimetypes.add_type("image/avif", ".avif")
mimetypes.add_type("image/webp", ".webp")

thumb_slots = threading.Semaphore(max(2, (os.cpu_count() or 4) // 2))


class ApiError(Exception):
    def __init__(self, message, status=HTTPStatus.BAD_REQUEST):
        super().__init__(message)
        self.status = status


# --- Archivos -----------------------------------------------------------------

def kind_of(p: Path) -> str:
    ext = p.suffix.lower()
    return "video" if ext in VIDEO_EXT else "gif" if ext in GIF_EXT else "image"


def safe_path(rel) -> Path:
    """Resuelve una ruta relativa y garantiza que quede dentro de WALL_DIR."""
    if not isinstance(rel, str) or not rel or "\x00" in rel:
        raise ApiError("Ruta inválida")
    p = (WALL_DIR / rel).resolve()
    if WALL_DIR not in p.parents:
        raise ApiError("Ruta fuera de la carpeta de fondos", HTTPStatus.FORBIDDEN)
    return p


def safe_wallpaper(rel) -> Path:
    p = safe_path(rel)
    if not p.is_file() or p.suffix.lower() not in ALL_EXT:
        raise ApiError("No existe ese fondo", HTTPStatus.NOT_FOUND)
    return p


def target_dir(theme, variant) -> Path:
    theme = (theme or "").strip()
    if not THEME_RE.match(theme) or theme.startswith("."):
        raise ApiError("Nombre de tema inválido (letras, números, espacios, - _ . +)")
    if variant not in VARIANTS:
        raise ApiError("La variante debe ser Dark o Light")
    return WALL_DIR / theme / variant


def clean_filename(name, keep_ext=None) -> str:
    name = Path(str(name)).name.strip().replace("\x00", "")
    stem, ext = os.path.splitext(name)
    ext = (keep_ext or ext).lower()
    if ext not in ALL_EXT:
        raise ApiError(f"Formato no soportado: {ext or 'sin extensión'}")
    stem = re.sub(r"[^\w .()+-]", "_", stem).strip(" .") or "fondo"
    return stem[:120] + ext


def unique_path(p: Path) -> Path:
    if not p.exists():
        return p
    for i in range(1, 10_000):
        c = p.with_name(f"{p.stem}-{i}{p.suffix}")
        if not c.exists():
            return c
    raise ApiError("Demasiados archivos con ese nombre")


def rel(p: Path) -> str:
    return str(p.relative_to(WALL_DIR))


def current_wallpaper():
    cur = None
    try:
        cur = Path(STATE.read_text().strip()).resolve()
    except OSError:
        pass
    if not cur or not cur.is_file():
        try:
            out = subprocess.run(["awww", "query"], capture_output=True, text=True, timeout=3).stdout
            m = re.search(r"image: (.+)", out)
            cur = Path(m.group(1).strip()).resolve() if m else None
        except (OSError, subprocess.SubprocessError):
            cur = None
    if cur and WALL_DIR in cur.parents:
        return rel(cur)
    return None


def follow_current(old: Path, new: Path):
    """Si se movió/renombró el fondo actual, actualizar el estado de wallpaper.sh."""
    try:
        if STATE.exists() and Path(STATE.read_text().strip()).resolve() == old:
            STATE.write_text(f"{new}\n")
    except OSError:
        pass


def list_wallpapers():
    items = []
    for root, dirs, files in os.walk(WALL_DIR):
        dirs[:] = sorted(d for d in dirs if not d.startswith("."))
        for f in files:
            p = Path(root) / f
            if f.startswith(".") or p.suffix.lower() not in ALL_EXT:
                continue
            parts = p.relative_to(WALL_DIR).parts
            st = p.stat()
            items.append({
                "path": rel(p),
                "name": f,
                "theme": parts[0] if len(parts) > 1 else "",
                "variant": parts[1] if len(parts) > 2 else "",
                "kind": kind_of(p),
                "size": st.st_size,
                "mtime": int(st.st_mtime),
            })
    items.sort(key=lambda i: (i["theme"].lower(), i["variant"], i["name"].lower()))
    themes = sorted((d.name for d in WALL_DIR.iterdir() if d.is_dir() and not d.name.startswith(".")),
                    key=str.lower)
    return {
        "items": items,
        "themes": themes,
        "current": current_wallpaper(),
        "mpvpaper": shutil.which("mpvpaper") is not None,
    }


def thumbnail(p: Path) -> Path:
    st = p.stat()
    key = hashlib.md5(f"{p}|{st.st_mtime_ns}|{st.st_size}".encode()).hexdigest()
    out = THUMBS / f"{key}.jpg"
    if out.exists():
        return out
    THUMBS.mkdir(parents=True, exist_ok=True)
    tmp = THUMBS / f".{key}.{threading.get_ident()}.jpg"
    resize = ["-filter", "Triangle", "-strip", "-thumbnail", "480x270^", "-gravity", "center",
              "-extent", "480x270", "-quality", "82", str(tmp)]
    with thumb_slots:
        if out.exists():
            return out
        try:
            if kind_of(p) == "video":
                frame = b""
                for seek in (["-ss", "1"], []):
                    frame = subprocess.run(
                        ["ffmpeg", "-loglevel", "error", *seek, "-i", str(p), "-frames:v", "1",
                         "-f", "image2pipe", "-vcodec", "png", "-"],
                        capture_output=True, timeout=60, stdin=subprocess.DEVNULL).stdout
                    if frame:
                        break
                if frame:
                    subprocess.run(["magick", "-", *resize], input=frame, capture_output=True, timeout=60)
            else:
                subprocess.run(["magick", f"{p}[0]", *resize], capture_output=True, timeout=60,
                               stdin=subprocess.DEVNULL)
            if not tmp.exists():
                raise ApiError("No se pudo generar la miniatura", HTTPStatus.UNPROCESSABLE_ENTITY)
            tmp.replace(out)
        finally:
            tmp.unlink(missing_ok=True)
    return out


def wallust_colors():
    try:
        data = json.loads(WALLUST.read_text())
        return {**data.get("special", {}), **data.get("colors", {})}
    except (OSError, ValueError):
        return {}


# --- HTTP -----------------------------------------------------------------------

class Handler(BaseHTTPRequestHandler):
    server_version = "wallpanel/1.0"
    protocol_version = "HTTP/1.1"

    def log_message(self, fmt, *args):  # solo errores al journal
        if len(args) > 1 and str(args[1])[:1] in "45":
            super().log_message(fmt, *args)

    # -- respuestas
    def send_json(self, obj, status=HTTPStatus.OK):
        body = json.dumps(obj, ensure_ascii=False).encode()
        self.send_response(status)
        self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Cache-Control", "no-store")
        self.end_headers()
        self.wfile.write(body)

    def send_error_json(self, message, status):
        self.send_json({"error": message}, status)

    def send_file(self, p: Path, cache="no-cache"):
        size = p.stat().st_size
        ctype = mimetypes.guess_type(p.name)[0] or "application/octet-stream"
        start, end, status = 0, size - 1, HTTPStatus.OK
        rng = self.headers.get("Range")
        if rng and (m := re.fullmatch(r"bytes=(\d*)-(\d*)", rng.strip())):
            a, b = m.groups()
            if a == "" and b:
                start = max(0, size - int(b))
            elif a:
                start = int(a)
                end = min(int(b), size - 1) if b else size - 1
            if start > end or start >= size:
                self.send_response(HTTPStatus.REQUESTED_RANGE_NOT_SATISFIABLE)
                self.send_header("Content-Range", f"bytes */{size}")
                self.send_header("Content-Length", "0")
                self.end_headers()
                return
            status = HTTPStatus.PARTIAL_CONTENT
        length = end - start + 1
        self.send_response(status)
        self.send_header("Content-Type", ctype)
        self.send_header("Content-Length", str(length))
        self.send_header("Accept-Ranges", "bytes")
        self.send_header("Cache-Control", cache)
        self.send_header("X-Content-Type-Options", "nosniff")
        if status == HTTPStatus.PARTIAL_CONTENT:
            self.send_header("Content-Range", f"bytes {start}-{end}/{size}")
        self.end_headers()
        if self.command == "HEAD":
            return
        with open(p, "rb") as f:
            f.seek(start)
            while length > 0:
                chunk = f.read(min(CHUNK, length))
                if not chunk:
                    break
                self.wfile.write(chunk)
                length -= len(chunk)

    # -- seguridad
    def host_ok(self):
        return self.headers.get("Host", "") in ALLOWED_HOSTS

    def mutation_ok(self):
        origin = self.headers.get("Origin")
        site = self.headers.get("Sec-Fetch-Site")
        return (self.headers.get("X-Wallpanel") == "1"
                and (origin is None or origin in ALLOWED_ORIGINS)
                and (site is None or site in ("same-origin", "none")))

    def read_json(self):
        n = int(self.headers.get("Content-Length") or 0)
        if n <= 0 or n > 64 * 1024:
            raise ApiError("Petición vacía o demasiado grande")
        try:
            data = json.loads(self.rfile.read(n))
        except ValueError:
            raise ApiError("JSON inválido")
        if not isinstance(data, dict):
            raise ApiError("JSON inválido")
        return data

    # -- despacho
    def handle_safe(self, fn):
        try:
            if not self.host_ok():
                raise ApiError("Host no permitido", HTTPStatus.FORBIDDEN)
            fn()
        except ApiError as e:
            self.close_connection = True  # puede quedar cuerpo sin leer (p. ej. una subida rechazada)
            self.send_error_json(str(e), e.status)
        except (BrokenPipeError, ConnectionResetError):
            pass
        except Exception as e:  # noqa: BLE001 - devolver el error al panel en vez de colgar
            self.log_error("error: %r", e)
            try:
                self.send_error_json(f"Error interno: {e}", HTTPStatus.INTERNAL_SERVER_ERROR)
            except OSError:
                pass

    def do_HEAD(self):
        self.do_GET()

    def do_GET(self):
        self.handle_safe(self.route_get)

    def do_POST(self):
        self.handle_safe(self.route_mutation)

    def do_PUT(self):
        self.handle_safe(self.route_mutation)

    def do_OPTIONS(self):  # sin CORS: el navegador bloquea cualquier otra web
        self.send_error_json("No permitido", HTTPStatus.METHOD_NOT_ALLOWED)

    def route_get(self):
        url = urllib.parse.urlsplit(self.path)
        q = urllib.parse.parse_qs(url.query)
        arg = (q.get("p") or [""])[0]
        if url.path in ("/", "/index.html"):
            self.send_file(STATIC / "index.html")
        elif url.path == "/api/list":
            self.send_json(list_wallpapers())
        elif url.path == "/api/colors":
            self.send_json(wallust_colors())
        elif url.path == "/thumb":
            self.send_file(thumbnail(safe_wallpaper(arg)), cache="max-age=31536000, immutable")
        elif url.path == "/file":
            self.send_file(safe_wallpaper(arg))
        else:
            raise ApiError("No encontrado", HTTPStatus.NOT_FOUND)

    def route_mutation(self):
        if not self.mutation_ok():
            raise ApiError("Petición bloqueada (origen no local)", HTTPStatus.FORBIDDEN)
        url = urllib.parse.urlsplit(self.path)
        routes = {
            ("PUT", "/api/upload"): self.api_upload,
            ("POST", "/api/apply"): self.api_apply,
            ("POST", "/api/delete"): self.api_delete,
            ("POST", "/api/move"): self.api_move,
            ("POST", "/api/rename"): self.api_rename,
        }
        fn = routes.get((self.command, url.path))
        if not fn:
            raise ApiError("No encontrado", HTTPStatus.NOT_FOUND)
        fn(urllib.parse.parse_qs(url.query))

    # -- acciones
    def api_upload(self, q):
        get = lambda k: (q.get(k) or [""])[0]
        folder = target_dir(get("theme"), get("variant"))
        name = clean_filename(get("name"))
        n = int(self.headers.get("Content-Length") or 0)
        if n <= 0:
            raise ApiError("Archivo vacío")
        if n > MAX_UPLOAD:
            raise ApiError("Archivo demasiado grande (máx. 4 GB)", HTTPStatus.REQUEST_ENTITY_TOO_LARGE)
        folder.mkdir(parents=True, exist_ok=True)
        dest = unique_path(folder / name)
        part = folder / f".{dest.name}.part"
        try:
            with open(part, "wb") as f:
                left = n
                while left > 0:
                    chunk = self.rfile.read(min(CHUNK, left))
                    if not chunk:
                        raise ApiError("La subida se cortó")
                    f.write(chunk)
                    left -= len(chunk)
            dest = unique_path(dest)
            part.rename(dest)
        finally:
            part.unlink(missing_ok=True)
        self.send_json({"path": rel(dest)}, HTTPStatus.CREATED)

    def api_apply(self, _q):
        p = safe_wallpaper(self.read_json().get("path"))
        if kind_of(p) == "video" and not shutil.which("mpvpaper"):
            raise ApiError("Para fondos de video falta instalar mpvpaper (yay -S mpvpaper)")
        subprocess.Popen([str(WALLPAPER_SH), "set", str(p)], start_new_session=True,
                         stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        self.send_json({"ok": True})

    def api_delete(self, _q):
        p = safe_wallpaper(self.read_json().get("path"))
        r = subprocess.run(["gio", "trash", str(p)], capture_output=True, text=True, timeout=15)
        if r.returncode != 0:
            raise ApiError(f"No se pudo mover a la papelera: {r.stderr.strip()}", HTTPStatus.INTERNAL_SERVER_ERROR)
        self.send_json({"ok": True})

    def api_move(self, _q):
        data = self.read_json()
        p = safe_wallpaper(data.get("path"))
        folder = target_dir(data.get("theme"), data.get("variant"))
        if folder.resolve() == p.parent:
            return self.send_json({"path": rel(p)})
        folder.mkdir(parents=True, exist_ok=True)
        dest = unique_path(folder / p.name)
        p.rename(dest)
        follow_current(p, dest)
        self.send_json({"path": rel(dest)})

    def api_rename(self, _q):
        data = self.read_json()
        p = safe_wallpaper(data.get("path"))
        new = clean_filename(str(data.get("name", "")) + p.suffix, keep_ext=p.suffix)
        if new == p.name:
            return self.send_json({"path": rel(p)})
        dest = unique_path(p.with_name(new))
        p.rename(dest)
        follow_current(p, dest)
        self.send_json({"path": rel(dest)})


def main():
    WALL_DIR.mkdir(parents=True, exist_ok=True)
    httpd = ThreadingHTTPServer((HOST, PORT), Handler)
    httpd.daemon_threads = True
    print(f"Panel de fondos en http://{HOST}:{PORT}  ({WALL_DIR})", flush=True)
    try:
        httpd.serve_forever()
    except KeyboardInterrupt:
        pass


if __name__ == "__main__":
    main()

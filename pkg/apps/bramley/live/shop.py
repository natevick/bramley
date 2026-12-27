import http.server, json, os, re, struct, sys, urllib.parse

ALBUMS, PLAYLIST_SONGS = int(sys.argv[3]), 250
BAD_SIGNATURE, REFUSED_USER = "erutangis-laer-a-ton", "gate-user-refused"
DC = ([0, 1, 5, 1, 1, 1, 1, 1, 1, 0, 0, 0, 0, 0, 0, 0], list(range(12)))
AC = ([0, 0, 0, 1] + [0] * 12, [0])
WORDS = ["Amber", "Copper", "Drifting", "Evening", "Golden", "Harbour", "Lantern", "Midnight", "Northern", "Paper"]


def codes(table):
    code, out, at = 0, {}, 0
    for size, count in enumerate(table[0], 1):
        for _ in range(count):
            out[table[1][at]] = (code, size)
            code, at = code + 1, at + 1
        code <<= 1
    return out


def picture(side, colour):
    r, g, b = colour
    ycc = [0.299 * r + 0.587 * g + 0.114 * b - 128, -0.1687 * r - 0.3313 * g + 0.5 * b, 0.5 * r - 0.4187 * g - 0.0813 * b]
    dc, ac = codes(DC), codes(AC)
    bits = []

    def put(code, size):
        bits.append(format(code, f"0{size}b"))

    for block in range(((side + 7) // 8) ** 2):
        for part in ycc:
            level = round(part) if block == 0 else 0
            size = abs(level).bit_length()
            put(*dc[size])
            if size:
                put(level if level > 0 else level + (1 << size) - 1, size)
            put(*ac[0])
    text = "".join(bits)
    text += "1" * (-len(text) % 8)
    data = int(text, 2).to_bytes(len(text) // 8, "big").replace(b"\xff", b"\xff\x00")

    def mark(kind, body):
        return b"\xff" + bytes([kind]) + struct.pack(">H", len(body) + 2) + body

    out = b"\xff\xd8" + mark(0xDB, b"\x00" + b"\x08" + b"\x01" * 63)
    out += mark(0xC0, struct.pack(">BHHB", 8, side, side, 3) + bytes([1, 0x11, 0, 2, 0x11, 0, 3, 0x11, 0]))
    out += mark(0xC4, b"\x00" + bytes(DC[0]) + bytes(DC[1])) + mark(0xC4, b"\x10" + bytes(AC[0]) + bytes(AC[1]))
    return out + mark(0xDA, bytes([3, 1, 0, 2, 0, 3, 0, 0, 63, 0])) + data + b"\xff\xd9"


def row(kind, n):
    look = {"name": f"{WORDS[n % 10]} {n}", "artistName": "Nobody in Particular", "trackCount": 9, "durationInMillis": 200000}
    look["artwork"] = {"url": f"https://a1.mzstatic.com/made-up/{n}/{{w}}x{{h}}bb.jpg", "width": 1000, "height": 1000}
    mark = {"library-albums": "l.", "library-songs": "i.", "library-playlists": "p.", "library-artists": "r."}.get(kind, "")
    look["playParams"] = {"id": f"{mark}{n}", "kind": kind.split("-")[-1][:-1]}
    return {"id": f"{mark}{n}", "type": kind, "attributes": look}


def page(path, query, kind, total):
    start = int(query.get("offset", ["0"])[0])
    end = min(start + int(query.get("limit", ["100"])[0]), total)
    body = {"data": [row(kind, n) for n in range(start, end)], "meta": {"total": total}}
    if end < total:
        body["next"] = f"{path}?offset={end}"
    return body


class Shop(http.server.BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def log_message(self, *_):
        pass

    def answer(self, kind, body, status=200):
        self.send_response(status)
        self.send_header("Content-Type", kind)
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def do_GET(self):
        url = urllib.parse.urlsplit(self.path)
        _, host, rest = url.path.split("/", 2)
        path, query = "/" + rest, urllib.parse.parse_qs(url.query)
        with open(sys.argv[2], "a") as log:
            log.write(f"{host} {path}\n")
        shot = re.search(r"/made-up/(\d+)/(\d+)x", path)
        if host.endswith("mzstatic.com") and shot:
            return self.answer("image/jpeg", picture(int(shot[2]), (255, int(shot[1]) % 60, 0)))
        if self.headers.get("Authorization", "").endswith(BAD_SIGNATURE):
            return self.answer("application/json", b'{"errors":[{"status":"401","code":"40100"}]}', 401)
        if self.headers.get("Music-User-Token") == REFUSED_USER and path.startswith("/v1/me/"):
            return self.answer("application/json", b'{"errors":[{"status":"403","code":"40300"}]}', 403)
        totals = {"albums": ALBUMS, "songs": 300, "playlists": 12, "artists": 40}
        name = path.rsplit("/", 1)[-1]
        if path == "/v1/me/storefront":
            body = {"data": [{"id": "us", "type": "storefronts"}]}
        elif path.startswith("/v1/me/library/") and name in totals and path.count("/") == 4:
            body = page(path, query, "library-" + name, totals[name])
        elif re.fullmatch(r"/v1/me/library/playlists/p\.\d+/tracks", path):
            body = page(path, query, "library-songs", PLAYLIST_SONGS)
        elif path.endswith("/search"):
            body = {"results": {k: {"data": [row(k, n) for n in range(4)]} for k in ("songs", "albums", "artists", "playlists")}}
        else:
            body = {"data": []}
        self.answer("application/json", json.dumps(body).encode())


class Door(http.server.ThreadingHTTPServer):
    daemon_threads = True


door = Door(("127.0.0.1", 0), Shop)
with open(sys.argv[1] + ".new", "w") as f:
    f.write(str(door.server_address[1]))
os.rename(sys.argv[1] + ".new", sys.argv[1])
door.serve_forever()

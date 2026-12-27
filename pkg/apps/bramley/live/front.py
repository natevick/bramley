import http.server, os, ssl, sys, urllib.error, urllib.request

port_file, log_file, cert, key, shop, page = sys.argv[1:]
CDN = "js-cdn.music.apple.com"
OURS = (CDN, "api.music.apple.com", "a1.mzstatic.com")
TOKENS = ("Authorization", "Music-User-Token")
door_tls = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
door_tls.load_cert_chain(cert, key)
direct = urllib.request.build_opener(urllib.request.ProxyHandler({}))


class Front(http.server.BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"
    host = None

    def log_message(self, *_):
        pass

    def do_CONNECT(self):
        host = self.path.rsplit(":", 1)[0]
        with open(log_file, "a") as log:
            log.write(f"{'ours' if host in OURS else 'outside'} {host}\n")
        if host not in OURS or self.host:
            return self.send_error(403)
        self.send_response(200)
        self.end_headers()
        self.host = host
        self.connection = door_tls.wrap_socket(self.connection, server_side=True)
        self.rfile = self.connection.makefile("rb")
        self.wfile = self.connection.makefile("wb", buffering=0)
        self.close_connection = False

    def do_GET(self):
        if not self.host:
            return self.send_error(403)
        if self.host == CDN:
            name = os.path.basename(self.path)
            status, kind, body = 200, "text/javascript", open(os.path.join(page, name), "rb").read()
        else:
            ask = urllib.request.Request(f"{shop}/{self.host}{self.path}", headers={k: self.headers[k] for k in TOKENS if self.headers[k]})
            try:
                reply = direct.open(ask, timeout=10)
            except urllib.error.HTTPError as refused:
                reply = refused
            with reply:
                status, kind, body = reply.status, reply.headers["Content-Type"], reply.read()
        with open(log_file, "a") as log:
            log.write(f"served {self.host}{self.path.split('?')[0]}\n")
        self.send_response(status)
        self.send_header("Content-Type", kind)
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)


class Door(http.server.ThreadingHTTPServer):
    daemon_threads = True


door = Door(("127.0.0.1", 0), Front)
with open(port_file + ".new", "w") as f:
    f.write(str(door.server_address[1]))
os.rename(port_file + ".new", port_file)
door.serve_forever()
